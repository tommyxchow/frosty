import 'dart:async';
import 'dart:io';

import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:frosty/addresses.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/constants.dart';
import 'package:frosty/main.dart';
import 'package:frosty/screens/settings/stores/user_store.dart';
import 'package:frosty/services/cookie_extractor.dart';
import 'package:frosty/utils/twitch_oauth_scopes.dart';
import 'package:frosty/widgets/alert_message.dart';
import 'package:frosty/widgets/frosty_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobx/mobx.dart';
import 'package:webview_flutter/webview_flutter.dart';

part 'auth_store.g.dart';

class AuthStore = AuthBase with _$AuthStore;

/// What Twitch says about the token in use.
enum SignInCheck {
  /// It works, so a refusal was about something else.
  good,

  /// It ran out or was taken back, and the person is signed out now.
  ended,

  /// Twitch couldn't be asked, or it no longer matters.
  unknown,
}

abstract class AuthBase with Store {
  /// Secure storage to store tokens.
  static const _storage = FlutterSecureStorage();

  /// The shared_preferences key for the default token.
  static const _defaultTokenKey = 'default_token';

  /// The shared_preferences key for the user token.
  static const _userTokenKey = 'user_token';

  /// The secure storage key for the GQL web cookie token.
  static const _gqlTokenKey = 'gql_token';

  /// Twitch user id that opted into moderator scopes on this device.
  static const _moderatorOptInUserIdKey = 'moderator_scopes_opt_in_user_id';

  /// Last logged-in Twitch user id (kept across logout for re-login scope choice).
  static const _lastUserIdKey = 'last_user_id';

  /// The offers of new permissions that someone closed on this device.
  static const _closedOffersKey = 'closed_permission_offers';

  /// The Twitch API service for making requests.
  final TwitchApi twitchApi;

  /// Timer used to retry authentication when offline or on transient failures.
  Timer? _reconnectTimer;

  /// The last start, which may still be under way.
  Future<void>? _initAttempt;

  /// The reconnection attempt under way, if there is one.
  Future<void>? _reconnectAttempt;

  /// Retry count for reconnection attempts.
  var _reconnectAttempts = 0;

  /// Attempts made 10 seconds apart before slowing down to one a minute.
  static const _quickReconnectAttempts = 5;

  /// The MobX store containing information relevant to the current user.
  late final UserStore user;

  /// The user token used to authenticate with the Twitch API.
  @readonly
  String? _token;

  /// Web cookie token extracted from the login WebView for GQL ad-free playback.
  @readonly
  String? _gqlToken;

  /// Whether the user is logged in or not.
  @readonly
  var _isLoggedIn = false;

  /// Goes up whenever someone gets through the login page, also when someone was
  /// signed in already. An open chat has to connect again with the new token.
  @readonly
  var _signIns = 0;

  /// OAuth scopes granted to the current user token.
  @readonly
  var _grantedScopes = ObservableList<String>();

  /// Twitch user id that previously enabled moderator tools on this device.
  String? _moderatorOptInUserId;

  /// Last known Twitch user id, retained after logout for scope selection.
  String? _lastUserId;

  /// Whether the current token includes every moderator scope Frosty needs.
  @computed
  bool get hasModeratorScopes => isAllowed(TwitchFeature.moderatorTools);

  /// Whether the current token includes everything [feature] needs.
  bool isAllowed(TwitchFeature feature) => missingTwitchScopes(
    granted: _grantedScopes,
    required: feature.scopes,
  ).isEmpty;

  /// The names of the [TwitchFeature]s whose offer someone closed.
  @observable
  var _closedOffers = const <String>{};

  /// Whether to offer signing in again for [feature], which the sign-in in use
  /// is too old for. Never again once someone closed it.
  bool shouldOffer(TwitchFeature feature) =>
      _isLoggedIn && !isAllowed(feature) && !_closedOffers.contains(feature.name);

  @action
  Future<void> closeOffer(TwitchFeature feature) async {
    _closedOffers = {..._closedOffers, feature.name};
    await _save(_closedOffersKey, _closedOffers.join(','));
  }

  /// Authentication headers for Twitch API requests.
  @computed
  Map<String, String> get headersTwitch => {
    if (_token != null) 'Authorization': 'Bearer $_token',
    'Client-Id': clientId,
  };

  /// Error flag that will be non-null and contain an error message if login failed.
  @readonly
  String? _error;

  /// Goes up whenever someone signs out, so that work still running for the
  /// sign-in before it can tell, and leaves things alone.
  var _signOuts = 0;

  /// The latest [login] and [logout], for a new sign-in to wait for.
  Future<void>? _loginAttempt;
  Future<void>? _logoutAttempt;

  /// How many logins are going on.
  var _logins = 0;

  /// The [checkSignIn] under way, if there is one.
  Future<SignInCheck>? _signInCheck;

  final DateTime Function() _now;

  /// When Twitch was last asked about a token.
  DateTime? _checkedAt;

  /// Whether it is time to ask Twitch about the token again. It wants every app
  /// to do that once an hour.
  bool get isSignInCheckDue {
    final checkedAt = _checkedAt;
    return _isLoggedIn &&
        checkedAt != null &&
        _now().difference(checkedAt) >= const Duration(hours: 1);
  }

  /// How many times the token is being checked or replaced right now.
  var _tokenChecks = 0;
  Completer<void>? _tokenCheck;

  /// While the token is being checked or replaced, this ends with it. A request
  /// sent before could be refused for a token that ran out.
  Future<void>? get tokenCheck => _tokenCheck?.future;

  void _startTokenCheck() {
    _tokenChecks++;
    _tokenCheck ??= Completer();
  }

  void _endTokenCheck() {
    if (--_tokenChecks > 0) return;
    _tokenCheck?.complete();
    _tokenCheck = null;
  }

  /// Whether the login page got someone signed in. Null until Twitch sends an
  /// answer back.
  Future<bool>? _loginPageAnswer;

  /// Navigation handler for the login webview. Fires on every navigation request (whenever the URL changes).
  ///
  /// [findLoginPage] gives the page it is on, or null once that is gone. It can
  /// close before Twitch is done, and then what is below it stays.
  NavigationDecision handleNavigation({
    required NavigationRequest request,
    required Route<void>? Function() findLoginPage,
    Widget? routeAfter,
    TwitchFeature? adds,
  }) {
    // Check if the URL is the redirect URI.
    if (request.url.startsWith(twitchLoginDoneUrl)) {
      // Extract the token from the query parameters.
      final uri = Uri.parse(request.url.replaceFirst('#', '?'));
      final token = uri.queryParameters['access_token'];

      if (token != null) {
        _loginPageAnswer = adds != null
            ? allowFeature(adds, token: token, loginPage: findLoginPage())
            : login(token: token).then((_) => _isLoggedIn && _token == token);
      } else if (uri.queryParameters['error'] case final error?) {
        _loginPageAnswer = Future.value(false);
        if (adds != null) {
          _showNotAllowed(
            adds,
            "${adds.notGranted} You're still logged in.",
          );
        } else if (error == 'access_denied') {
          _showMessage("Twitch login canceled. Frosty wasn't given access.");
        } else {
          _showLoginRefused();
        }
      }
    }

    // Check if the URL has been redirected to "https://www.twitch.tv/?no-reload=true".
    // When redirected to the redirect_uri, there will be another redirect to "https://www.twitch.tv/?no-reload=true".
    // Checking for this will ensure that the user has automatically logged in to Twitch on the WebView itself.
    if (request.url == twitchHomeAfterLoginUrl) {
      unawaited(_linkWebSession());

      // A page that adds a permission closes itself once that worked, so nobody
      // goes back to a half-applied session.
      if (adds != null) {
        return NavigationDecision.navigate;
      }

      final loginPage = findLoginPage();
      final navigator = navigatorKey.currentState;
      if (loginPage == null || !loginPage.isActive || navigator == null) {
        return NavigationDecision.navigate;
      }

      // Its help or a question can be on top.
      navigator.popUntil((route) => route == loginPage);
      // Pop the WebView to return to the previous screen
      navigator.pop();
      if (routeAfter != null) {
        navigator.push(MaterialPageRoute(builder: (context) => routeAfter));
      }
    }

    // Always allow navigation to the next URL.
    return NavigationDecision.navigate;
  }

  WebViewController createAuthWebViewController({
    required Route<void>? Function() findLoginPage,
    Widget? routeAfter,
    TwitchFeature? adds,
  }) {
    _loginPageAnswer = null;
    final webViewController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted);
    if (Platform.isIOS) {
      // Google refuses to sign anyone in from a page inside an app (error 403:
      // disallowed_useragent), so this gives the name of Safari.
      webViewController.setUserAgent(
        'Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1',
      );
    }

    final browserName = Platform.isIOS
        ? null
        : _AndroidBrowserName(webViewController);

    final scopes = twitchSignInScopes(
      extra: {
        ?adds,
        if (_shouldIncludeModeratorScopes) TwitchFeature.moderatorTools,
      },
    );

    return webViewController
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            NavigationDecision decide() => handleNavigation(
              request: request,
              findLoginPage: findLoginPage,
              routeAfter: routeAfter,
              adds: adds,
            );
            // Waiting here holds the page back until it gets the right name.
            return browserName?.changeFor(request)?.then((_) => decide()) ??
                decide();
          },
          onWebResourceError: (error) {
            debugPrint('Auth WebView error: ${error.description}');
          },
          onPageFinished: (_) async {
            try {
              await webViewController.runJavaScript('''
                {
                  function modifyElement(element) {
                    element.style.maxHeight = '20vh';
                    element.style.overflow = 'auto';
                  }

                  const observer = new MutationObserver((mutations) => {
                    for (let mutation of mutations) {
                      if (mutation.type === 'childList') {
                        const element = document.querySelector('.fAVISI');
                        if (element) {
                          modifyElement(element);
                          observer.disconnect();
                          break;
                        }
                      }
                    }
                  });

                  observer.observe(document.body, {
                    childList: true,
                    subtree: true
                  });
                }
                ''');
            } catch (e) {
              debugPrint('Auth WebView JavaScript error: $e');
            }
          },
        ),
      )
      ..loadRequest(
        Uri.parse('$twitchOAuthUrl/authorize').replace(
          queryParameters: {
            'client_id': clientId,
            'redirect_uri': twitchLoginDoneUrl,
            'response_type': 'token',
            'scope': scopes.join(' '),
            'force_verify': 'true',
          },
        ),
      );
  }

  /// Shows a dialog verifying that the user is sure they want to block/unblock the target user.
  Future<void> showBlockDialog(
    BuildContext context, {
    required String targetUser,
    required String targetUserId,
  }) {
    final isBlocked = user.blockedUsers
        .where((blockedUser) => blockedUser.userId == targetUserId)
        .isNotEmpty;

    final action = isBlocked ? 'Unblock' : 'Block';

    final message = isBlocked
        ? "You'll see them again in channel lists, search results, and chat."
        : "You won't see them in channel lists, search results, or chat. "
              'You still see them in chats you moderate.';

    void onPressed() {
      if (isBlocked) {
        user.unblock(targetId: targetUserId);
      } else {
        user.block(targetId: targetUserId, displayName: targetUser);
      }
      Navigator.pop(context);
    }

    return showDialog(
      context: context,
      builder: (context) => FrostyDialog(
        title: '$action $targetUser?',
        message: message,
        actions: [
          TextButton(
            onPressed: Navigator.of(context).pop,
            child: const Text('Cancel'),
          ),
          FilledButton(onPressed: onPressed, child: Text(action)),
        ],
      ),
    );
  }

  AuthBase({
    required this.twitchApi,
    @visibleForTesting DateTime Function() now = DateTime.now,
  }) : _now = now {
    user = UserStore(
      twitchApi: twitchApi,
      hasModeratorScopes: () => hasModeratorScopes,
    );
  }

  bool get _shouldIncludeModeratorScopes {
    // The new sign-in replaces this one, and must not be able to do less.
    if (hasModeratorScopes) return true;
    final currentId = user.details?.id;
    if (currentId != null && currentId == _moderatorOptInUserId) {
      return true;
    }
    // After logout, still request mod scopes for the same opted-in account.
    if (currentId == null &&
        _lastUserId != null &&
        _lastUserId == _moderatorOptInUserId) {
      return true;
    }
    return false;
  }

  /// Saves the web session of the login page, unless the page didn't get anyone
  /// signed in. It could be someone else's then.
  Future<void> _linkWebSession() async {
    if (await (_loginPageAnswer ?? Future.value(true))) {
      await _extractGqlToken();
    }
  }

  Future<void> _extractGqlToken() async {
    if (!_isLoggedIn) return;
    final signedInWith = _token;
    final signOuts = _signOuts;
    try {
      final token = await CookieExtractor.extractTwitchAuthToken();
      if (token != null && _token == signedInWith && _signOuts == signOuts) {
        runInAction(() {
          _gqlToken = token;
        });
        await _save(_gqlTokenKey, token);
      }
    } catch (e) {
      debugPrint('GQL token extraction failed: $e');
    }
  }

  /// Clears the stored web session token after Twitch rejects it, so the
  /// profile card reflects the unlinked state and future stream loads skip
  /// the doomed authenticated request.
  @action
  Future<void> invalidateGqlToken() async {
    _gqlToken = null;
    await _save(_gqlTokenKey, null);
  }

  /// Saves [value], or deletes what was saved when it is null. False when the
  /// phone can't, which must not get in the way of signing in or out.
  Future<bool> _save(String key, String? value) async {
    try {
      await _storage.write(key: key, value: value);
      return true;
    } catch (e) {
      debugPrint('Saving $key failed: $e');
      return false;
    }
  }

  void _setGrantedScopes(List<String> scopes) {
    _grantedScopes = ObservableList.of(scopes);
  }

  Future<void> _persistModeratorOptIn(String userId) async {
    if (_moderatorOptInUserId == userId) return;
    _moderatorOptInUserId = userId;
    await _save(_moderatorOptInUserIdKey, userId);
  }

  Future<void> _persistLastUserId(String? userId) async {
    if (_lastUserId == userId) return;
    _lastUserId = userId;
    await _save(_lastUserIdKey, userId);
  }

  /// Reads what was saved about the last sign-in and returns its token.
  ///
  /// Android can fail to read a single entry for good. Only the token is worth
  /// failing for: without one of the others the person is still signed in.
  Future<String?> _readSavedSignIn() async {
    Future<String?> readIfPossible(String key) async {
      try {
        return await _storage.read(key: key);
      } catch (e) {
        debugPrint('Reading $key failed: $e');
        return null;
      }
    }

    final signOuts = _signOuts;
    final (
      token,
      moderatorOptInUserId,
      lastUserId,
      gqlToken,
      closedOffers,
    ) = await (
      _storage.read(key: _userTokenKey),
      readIfPossible(_moderatorOptInUserIdKey),
      readIfPossible(_lastUserIdKey),
      readIfPossible(_gqlTokenKey),
      readIfPossible(_closedOffersKey),
    ).wait;
    if (_signOuts != signOuts) return null;
    _moderatorOptInUserId = moderatorOptInUserId;
    _lastUserId = lastUserId;
    _gqlToken = gqlToken;
    _closedOffers = {...?closedOffers?.split(',')};
    return token;
  }

  /// Switches to the saved guest token, or to a new one when it is missing or no
  /// longer valid.
  Future<void> _useGuestToken() async {
    _startTokenCheck();
    try {
      try {
        _token = await _storage.read(key: _defaultTokenKey);
      } catch (e) {
        debugPrint('Reading the guest token failed: $e');
        _token = null;
      }
      if (_token == null ||
          await _validateToken(token: _token!) == null) {
        _token = null;
        _token = await twitchApi.getDefaultToken();
        await _save(_defaultTokenKey, _token);
      }
    } finally {
      _endTokenCheck();
    }
  }

  /// Gets a guest token when there was none to get before, like at a start with
  /// no connection.
  @action
  Future<void> fetchMissingGuestToken() async {
    _startTokenCheck();
    try {
      final token = await twitchApi.getDefaultToken();
      // Someone may have signed in meanwhile.
      if (_token != null) return;
      _token = token;
      _error = null;
      await _save(_defaultTokenKey, token);
    } catch (e) {
      debugPrint('Getting a guest token failed: $e');
    } finally {
      _endTokenCheck();
    }
  }

  /// Initialize by retrieving a token if it does not already exist.
  @action
  Future<void> init() => _initAttempt = _init();

  @action
  Future<void> _init() async {
    final signOuts = _signOuts;
    var isChecking = true;
    void endCheck() {
      if (isChecking) _endTokenCheck();
      isChecking = false;
    }

    _startTokenCheck();
    try {
      try {
        _token = await _readSavedSignIn();
      } catch (e) {
        // Some phones can read it again later, so nothing is deleted. The app
        // opens as a guest until then.
        debugPrint('Reading the saved sign-in failed: $e');
        _token = null;
        if (_signOuts == signOuts) _startReconnectLoop();
      }
      if (_signOuts != signOuts) return;

      // If the token does not exist, get the default token.
      // Otherwise, log in.
      if (_token == null) {
        await _useGuestToken();
        if (_signOuts != signOuts) return;
        _setGrantedScopes(const []);
      } else {
        // Validate the existing token. If it fails, start reconnect loop.
        final TwitchTokenInfo info;
        try {
          final validated = await _validateToken(token: _token!);
          if (_signOuts != signOuts) return;
          if (validated == null) {
            await _signOut();
            return;
          }
          info = validated;
        } on ApiException catch (e) {
          debugPrint('Token validation failed: $e');
          if (_signOuts != signOuts) return;
          _isLoggedIn = false;
          _setGrantedScopes(const []);
          _startReconnectLoop();
          return;
        }

        _setGrantedScopes(info.scopes);
        endCheck();

        // Initialize the user store.
        await user.init();
        if (_signOuts != signOuts) return user.dispose();

        if (user.details != null) {
          _isLoggedIn = true;
          await _persistLastUserId(user.details!.id);
          _stopReconnectLoop();

          // Recover a missed web session link — the WebView cookie store may
          // still hold a valid auth-token from a previous login.
          if (_gqlToken == null) _extractGqlToken();
        }
      }

      FirebaseCrashlytics.instance.setCustomKey('is_logged_in', _isLoggedIn);
      _error = null;
    } catch (e) {
      debugPrint(e.toString());
      if (_signOuts != signOuts) return;
      _error = e.toString();
      // The connection can also drop after the token was checked. The loop ends
      // by itself when there is no saved sign-in.
      if (e is ApiException && e is! UnauthorizedException) {
        _startReconnectLoop();
      }
    } finally {
      endCheck();
    }
  }

  /// Logs in the user with the provided [token] and updates fields accordingly upon successful login.
  /// A token that [isPasted] didn't come from Twitch's login page.
  @action
  Future<void> login({required String token, bool isPasted = false}) {
    _logins++;
    return _loginAttempt = _login(
      token,
      isPasted: isPasted,
      after: _loginAttempt,
    ).whenComplete(() => _logins--);
  }

  @action
  Future<void> _login(
    String token, {
    required bool isPasted,
    required Future<void>? after,
  }) async {
    final signOuts = _signOuts;
    // Nothing that is still going on may finish on top of this sign-in.
    await after;
    await _logoutAttempt;
    await _signInCheck;
    await _initAttempt;
    final wasReconnecting = _reconnectTimer != null;
    _stopReconnectLoop();
    await _reconnectAttempt;

    var isSaved = false;
    try {
      // Validate the custom token.
      final info = await _validateToken(token: token);
      if (_signOuts != signOuts) return;
      // A token without a user belongs to an app, so nobody can sign in with it.
      if (info == null || info.userId == null) {
        _showLoginRefused();
        return;
      }
      _setGrantedScopes(info.scopes);

      // Replace the current default token with the new custom token.
      _token = token;

      // Store the user token.
      isSaved = await _save(_userTokenKey, token);
      if (_signOuts != signOuts) return;

      // Someone else's web session must not play their videos. Nobody is known
      // here when the phone couldn't read its storage.
      if (_lastUserId != info.userId) {
        await invalidateGqlToken();
        if (isPasted) await _clearWebCookies();
        if (_signOuts != signOuts) return;
      }

      // Initialize the user with the new token.
      try {
        await user.init();
        if (_signOuts != signOuts) return user.dispose();
      } catch (_) {
        // The old account's profile must not stay on the new account's token.
        // The same account's still counts.
        if (user.details?.id != info.userId) {
          user.dispose();
          _isLoggedIn = false;
          rethrow;
        }
      }

      // Set the login status to logged in.
      if (user.details != null) {
        _isLoggedIn = true;
        _signIns++;
        // Otherwise a failed start keeps hiding the account in settings.
        _error = null;
        await _persistLastUserId(user.details!.id);
        // A fresh login that already includes mod scopes (re-auth after opt-in)
        // should keep the opt-in flag for this account.
        if (hasModeratorScopes) {
          await _persistModeratorOptIn(user.details!.id);
        }
        FirebaseCrashlytics.instance.setCustomKey('is_logged_in', true);
        FirebaseCrashlytics.instance.setUserIdentifier(user.details!.id);
        _stopReconnectLoop();
      }
    } catch (e) {
      debugPrint('Login failed due to $e');
      if (_signOuts != signOuts) return;
      _showMessage(
        isSaved
            ? "Couldn't load your account yet. Frosty will keep trying."
            : e is NetworkException
            ? "Couldn't log you in. Check your internet connection and try again."
            : "Couldn't log you in. Try again in a moment.",
      );
    } finally {
      // The saved one is checked until Twitch answers, also when it is new.
      if ((wasReconnecting || isSaved) &&
          !_isLoggedIn &&
          _signOuts == signOuts) {
        _startReconnectLoop();
      }
    }
  }

  /// A snack bar and not a dialog, because the login page closes itself around
  /// the same time and would close a dialog instead.
  void _showLoginRefused() =>
      _showMessage("Twitch didn't accept that login. Try again.");

  void _showMessage(String message) {
    final context = navigatorKey.currentContext;
    if (context == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: AlertMessage(message: message, centered: false)),
    );
  }

  /// Adds the permissions of [feature] to the current session.
  ///
  /// Keeps the existing token until validation proves the new token is for the
  /// same user and includes every permission. On any failure, the old session is
  /// left untouched. Closes [loginPage] once it worked, unless someone already
  /// left it.
  @action
  Future<bool> allowFeature(
    TwitchFeature feature, {
    required String token,
    Route<void>? loginPage,
  }) async {
    await _signInCheck;
    final currentUserId = user.details?.id;
    if (currentUserId == null || !_isLoggedIn) {
      _showNotAllowed(
        feature,
        'Log in first, then ${feature.goal} in ${feature.place}.',
      );
      return false;
    }

    final signOuts = _signOuts;

    try {
      final info = await _validateToken(token: token);
      if (_signOuts != signOuts) return false;
      if (info == null) {
        _showNotAllowed(
          feature,
          "Twitch didn't accept that login. You're still logged in, so you can try again.",
        );
        return false;
      }

      if (info.userId != currentUserId) {
        // Twitch's login page still knows the other account.
        await _clearWebCookies();
        if (_signOuts != signOuts) return false;
        _showNotAllowed(
          feature,
          "That's another Twitch account. Try again with the one you're logged in with.",
        );
        return false;
      }

      final missing = missingTwitchScopes(
        granted: info.scopes,
        required: feature.scopes,
      );
      if (missing.isNotEmpty) {
        _showNotAllowed(
          feature,
          "${feature.notGranted} You're still logged in.",
        );
        return false;
      }

      // Commit only after all gates pass.
      _token = token;
      _setGrantedScopes(info.scopes);
      await Future.wait([
        _save(_userTokenKey, token),
        if (hasModeratorScopes) _persistModeratorOptIn(currentUserId),
      ]);
      if (feature == TwitchFeature.moderatorTools) {
        await user.refreshModeratedChannels();
      }

      if (loginPage != null && loginPage.isActive) {
        // Its help can be on top.
        navigatorKey.currentState
          ?..popUntil((route) => route == loginPage)
          ..pop();
      }
      return true;
    } catch (e) {
      debugPrint('Allowing ${feature.name} failed due to $e');
      _showNotAllowed(
        feature,
        "Something went wrong. You're still logged in, so you can try again.",
      );
      return false;
    }
  }

  void _showNotAllowed(TwitchFeature feature, String message) {
    final context = navigatorKey.currentContext;
    if (context == null) return;
    showDialog(
      context: context,
      builder: (dialogContext) => FrostyDialog(
        title: feature.failedTitle,
        message: message,
        actions: [
          TextButton(
            onPressed: Navigator.of(dialogContext).pop,
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  /// Logs out the current user, also from Twitch's own pages inside the app.
  ///
  /// A sign-in that ran out goes through [_signOut] alone. Nobody chose to leave
  /// then, so the login page still knows them.
  @action
  Future<void> logout() => _logoutAttempt = _logout();

  Future<void> _logout() async {
    _signOuts++;
    final webSession = _clearWebCookies();
    final deleted = await _signOut();
    await webSession;
    if (!deleted) {
      _showMessage(
        "You're logged out, but this phone couldn't delete your saved login. "
        'Frosty may log you back in the next time it opens.',
      );
    }
  }

  Future<void> _clearWebCookies() async {
    try {
      await WebViewCookieManager().clearCookies();
    } catch (e) {
      debugPrint('Clearing web cookies failed: $e');
    }
  }

  /// Asks Twitch about the token in use, after it refused something or because
  /// it [isSignInCheckDue]. A sign-in that ended is forgotten, and a guest's
  /// token that ran out is replaced.
  Future<SignInCheck> checkSignIn() =>
      _signInCheck ??= _checkSignIn().whenComplete(() => _signInCheck = null);

  Future<SignInCheck> _checkSignIn() async {
    final token = _token;
    final signOuts = _signOuts;
    // Starting, logging in and reconnecting check the token by themselves.
    bool isTokenInUse() =>
        token != null &&
        _token == token &&
        _signOuts == signOuts &&
        _logins == 0 &&
        _tokenCheck == null &&
        _reconnectTimer == null;
    if (!isTokenInUse()) return SignInCheck.unknown;

    try {
      final info = await _validateToken(token: token!);
      if (!isTokenInUse()) return SignInCheck.unknown;
      if (info != null) return SignInCheck.good;

      if (!_isLoggedIn) {
        await _useGuestToken();
        return SignInCheck.unknown;
      }
      _signOuts++;
      await _signOut();
      return SignInCheck.ended;
    } on ApiException catch (e) {
      debugPrint('Checking the token failed: $e');
      return SignInCheck.unknown;
    }
  }

  Future<TwitchTokenInfo?> _validateToken({required String token}) {
    _checkedAt = _now();
    return twitchApi.validateToken(token: token);
  }

  /// Forgets the current user and goes on as a guest. False when the phone
  /// couldn't delete the saved sign-in.
  @action
  Future<bool> _signOut() async {
    _startTokenCheck();
    try {
      return await _forgetSignIn();
    } finally {
      _endTokenCheck();
    }
  }

  Future<bool> _forgetSignIn() async {
    _stopReconnectLoop();
    await _persistLastUserId(user.details?.id ?? _lastUserId);

    // Delete the existing user token and GQL token.
    final deleted = await Future.wait([
      _save(_userTokenKey, null),
      _save(_gqlTokenKey, null),
    ]);
    _token = null;
    _gqlToken = null;
    _setGrantedScopes(const []);

    // Clear the user info.
    user.dispose();

    try {
      await _useGuestToken();
      _error = null;
    } catch (e) {
      debugPrint(e.toString());
      _error = e.toString();
    }

    // Set the login status to logged out.
    _isLoggedIn = false;
    FirebaseCrashlytics.instance.setCustomKey('is_logged_in', false);
    FirebaseCrashlytics.instance.setUserIdentifier('');
    return !deleted.contains(false);
  }

  /// Checks the saved sign-in again until Twitch answers. Not getting through
  /// says nothing about the sign-in, so only a refusal removes it.
  void _startReconnectLoop() {
    if (_reconnectTimer != null) return;
    _reconnectAttempts = 0;
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    late final Timer timer;
    timer = Timer(
      _reconnectAttempts < _quickReconnectAttempts
          ? const Duration(seconds: 10)
          : const Duration(minutes: 1),
      () async {
        _reconnectAttempts++;
        await (_reconnectAttempt = _tryReconnect());
        _reconnectAttempt = null;
        // Unless this attempt or something else ended the loop meanwhile.
        if (_reconnectTimer == timer) _scheduleReconnect();
      },
    );
    _reconnectTimer = timer;
  }

  Future<void> _tryReconnect() async {
    final signOuts = _signOuts;
    try {
      final stored = await _readSavedSignIn();
      if (stored == null) {
        _stopReconnectLoop();
        return;
      }

      final info = await _validateToken(token: stored);
      if (_signOuts != signOuts) return;
      if (info == null) {
        await _signOut();
        return;
      }

      // Token valid again — restore session.
      _token = stored;
      _setGrantedScopes(info.scopes);
      await user.init();
      if (_signOuts != signOuts) return user.dispose();
      if (user.details != null) {
        _isLoggedIn = true;
        await _persistLastUserId(user.details!.id);
        _error = null;
        _stopReconnectLoop();
      }
    } on ApiException catch (_) {
      // Continue trying
    } catch (e) {
      debugPrint('Reconnect loop error: $e');
    }
  }

  void _stopReconnectLoop() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempts = 0;
  }
}

/// Decides which browser name (user agent) each page of the login gets on
/// Android.
///
/// Twitch gets the phone's own. It checks that a browser is what it says it is,
/// and answers a password from one it doubts with "Your browser is not
/// currently supported". A made-up name fails that on some phones.
///
/// Google refuses to sign anyone in from a page inside an app (error 403:
/// disallowed_useragent), so it gets the same name without the marks of one.
class _AndroidBrowserName {
  _AndroidBrowserName(this._webView);

  final WebViewController _webView;
  var _isUnmarked = false;

  /// Changes the name when the page of [request] needs another one. Null when
  /// it doesn't.
  Future<void>? changeFor(NavigationRequest request) {
    final host = Uri.tryParse(request.url)?.host ?? '';
    final isTwitch = host == 'twitch.tv' || host.endsWith('.twitch.tv');
    // Google's sign-in passes through more addresses of its own, so only
    // Twitch changes the name back.
    final unmark = host == 'accounts.google.com' || (_isUnmarked && !isTwitch);
    if (unmark == _isUnmarked) return null;
    _isUnmarked = unmark;
    return unmark ? _unmark() : _webView.setUserAgent(null);
  }

  Future<void> _unmark() async {
    final own = await _webView.getUserAgent();
    await _webView.setUserAgent(
      own?.replaceFirst('; wv', '').replaceFirst(' Version/4.0', ''),
    );
  }
}

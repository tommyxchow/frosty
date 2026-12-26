import 'package:dio/dio.dart';
import 'package:frosty/addresses.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/main.dart';
import 'package:frosty/screens/onboarding/login_webview.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:frosty/utils/twitch_oauth_scopes.dart';
import 'package:frosty/widgets/frosty_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Dio interceptor that catches 401 Unauthorized errors and, when the sign-in
/// ended or needs more permissions, asks the user to log in again.
class UnauthorizedInterceptor extends Interceptor {
  final AuthStore _authStore;

  UnauthorizedInterceptor(this._authStore);

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    if (_authStore.isSignInCheckDue &&
        _isTwitchHelixOrOAuth(response.requestOptions.uri)) {
      _checkSignIn().then((check) => _askAboutSignIn(check, wasRefused: false));
    }
    handler.next(response);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    // Check if this is a 401 Unauthorized error on a Twitch Helix/OAuth request
    if (err.response?.statusCode == 401 &&
        _isTwitchHelixOrOAuth(err.requestOptions.uri)) {
      // For token validation requests, let the error propagate so validateToken can handle it
      if (err.requestOptions.uri.path.endsWith('/validate')) {
        handler.next(err);
        return;
      }

      final path = err.requestOptions.uri.path;

      // Background moderated-channels fetches must never nag — especially for
      // core-only tokens after an app upgrade.
      if (isTwitchModeratedChannelsPath(path)) {
        handler.reject(err);
        return;
      }

      // Getting a guest's token is part of the check below, which would wait
      // for itself here.
      if (!'${err.requestOptions.uri}'.startsWith(twitchHelixUrl)) {
        handler.reject(err);
        return;
      }

      // Others can be refused before this one. Then the login may already be
      // known to have ended, or somebody is asking Twitch about it now.
      final sentWith = err.requestOptions.headers['Authorization'];
      final running = _runningCheck;
      var check = running != null && running.login == sentWith
          ? await running.result
          : null;
      if (check == SignInCheck.ended ||
          sentWith != null && sentWith == _endedLogin) {
        handler.reject(err.copyWith(error: const LoginEndedException()));
        return;
      }

      // Moderator actions without scopes → opt-in Enable flow, not a generic
      // "missing permissions" re-login for core scopes.
      if (isTwitchModeratorActionPath(path) &&
          !_authStore.hasModeratorScopes) {
        _showAuthDialog(
          title: 'Turn on moderator tools',
          message: enableModeratorToolsDialogMessage(),
          primaryLabel: 'Turn on',
          onPrimary: () =>
              openAllowFeature(_authStore, TwitchFeature.moderatorTools),
        );
        handler.reject(err);
        return;
      }

      // Refused with a token that is no longer the current one, like a list that
      // was still loading when they signed out.
      if (sentWith == _authStore.headersTwitch['Authorization']) {
        check ??= await _checkSignIn();
      }

      handler.reject(
        check == SignInCheck.ended
            ? err.copyWith(error: const LoginEndedException())
            : err,
      );
      if (check == null) return;

      // Whoever asked gets to close their own menus first. They would close the
      // dialog too.
      await Future<void>.delayed(Duration.zero);
      await _askAboutSignIn(check, wasRefused: true);
      return;
    }

    // For non-401 errors, continue with normal error handling
    handler.next(err);
  }

  /// What requests had as their `Authorization` when their login ended. Others
  /// that were sent with it can still be refused later.
  String? _endedLogin;

  /// The login Twitch is being asked about, until they are logged out if it has
  /// ended.
  ({Object? login, Future<SignInCheck> result})? _runningCheck;

  Future<SignInCheck> _checkSignIn() async {
    final login = _authStore.headersTwitch['Authorization'];
    final result = _authStore.checkSignIn();
    _runningCheck = (login: login, result: result);
    try {
      final check = await result;
      if (check == SignInCheck.ended) _endedLogin = login;
      return check;
    } finally {
      _runningCheck = null;
    }
  }

  /// Says that the sign-in ended if the [check] found that. It also signed them
  /// out, which keeps the next refused request from asking again. A sign-in that
  /// lacks permissions still works, so that is only said when Twitch refused
  /// something.
  Future<void> _askAboutSignIn(
    SignInCheck check, {
    required bool wasRefused,
  }) async {
    final missingCore = missingTwitchScopes(granted: _authStore.grantedScopes);
    final hasEnded = check == SignInCheck.ended;
    final isMissingPermissions =
        wasRefused &&
        check == SignInCheck.good &&
        _authStore.isLoggedIn &&
        missingCore.isNotEmpty;
    if (!hasEnded && !isMissingPermissions) return;

    await _showAuthDialog(
      title: hasEnded
          ? 'Twitch ended your login'
          : 'Frosty needs your permission',
      message: unauthorizedDialogMessage(
        isLoggedIn: _authStore.isLoggedIn,
        grantedScopes: _authStore.grantedScopes,
      ),
      primaryLabel: 'Log in',
      onPrimary: () async {
        await navigatorKey.currentState?.push(
          MaterialPageRoute<void>(
            builder: (context) => Provider<AuthStore>.value(
              value: _authStore,
              child: const LoginWebView(),
            ),
          ),
        );
      },
    );
  }

  /// Asks once at a time. [onPrimary] ends when its page is closed, and nothing
  /// is asked on top of that page.
  Future<void> _showAuthDialog({
    required String title,
    required String message,
    required String primaryLabel,
    required Future<void> Function() onPrimary,
  }) async {
    final context = navigatorKey.currentContext;
    if (context == null || _isAsking) return;
    _isAsking = true;

    final isAccepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) {
        return FrostyDialog(
          title: title,
          message: message,
          actions: [
            TextButton(
              onPressed: Navigator.of(dialogContext).pop,
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(primaryLabel),
            ),
          ],
        );
      },
    );
    if (isAccepted ?? false) await onPrimary();
    _isAsking = false;
  }

  var _isAsking = false;

  bool _isTwitchHelixOrOAuth(Uri uri) {
    final url = uri.toString();
    return url.startsWith(twitchHelixUrl) ||
        url.startsWith(twitchOAuthUrl);
  }
}

/// Helix path for listing channels the user moderates.
bool isTwitchModeratedChannelsPath(String path) =>
    path.contains('/moderation/channels');

/// Helix paths for delete / ban / timeout / unban.
bool isTwitchModeratorActionPath(String path) =>
    path.contains('/moderation/chat') || path.contains('/moderation/bans');

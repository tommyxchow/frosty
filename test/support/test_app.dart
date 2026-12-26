/// The real app around one screen or store, with only its edges faked.
library;

import 'dart:async';
import 'dart:io';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/apis/bttv_api.dart';
import 'package:frosty/apis/ffz_api.dart';
import 'package:frosty/apis/seventv_api.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/apis/twitch_auth_interceptor.dart';
import 'package:frosty/apis/twitch_gql_api.dart';
import 'package:frosty/apis/unauthorized_interceptor.dart';
import 'package:frosty/main.dart' show MyApp, navigatorKey;
import 'package:frosty/screens/channel/chat/details/chat_details_store.dart';
import 'package:frosty/screens/channel/chat/stores/chat_assets_store.dart';
import 'package:frosty/screens/channel/chat/stores/chat_store.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:frosty/stores/global_assets_store.dart';
import 'package:frosty/theme.dart';
import 'package:frosty/utils/twitch_oauth_scopes.dart';
import 'package:frosty/widgets/still_pictures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'fake_http.dart';
import 'fake_phone.dart';
import 'fake_sockets.dart';
import 'records.dart';
import 'uncaught.dart';

/// Sizes in logical pixels.
const phonePortrait = Size(390, 844);
const phoneLandscape = Size(844, 390);

/// How much of the bottom of the app Android's three buttons cover.
const navigationBar = 48.0;

/// Runs [body] inside a signed-out app, then closes everything it opened. Works
/// in `testWidgets` and in `runWidgetCases`.
///
/// [settings] is saved settings as the app stores them, like
/// `{'chatDelay': 5.0}`. Anything left out has its default.
///
/// The app has already fetched its guest token, as it does before the first
/// screen. A test of that step passes `startUp: false` and calls
/// `app.auth.init()` itself.
Future<void> withApp(
  WidgetTester tester,
  Future<void> Function(TestApp app) body, {
  Map<String, dynamic> settings = const {},
  Map<String, String> secureStorage = const {},
  Map<String, Object> preferences = const {},
  bool startUp = true,
}) async {
  // The app's own logging only matters when a test fails.
  final log = debugPrint;
  debugPrint = (message, {wrapWidth}) => printOnFailure('$message');
  final phone = await fakePhone(
    secureStorage: secureStorage,
    preferences: preferences,
  );
  final sockets = await tester.runAsync(FakeSockets.start);
  final app = TestApp._(tester, phone, sockets!, settings);
  try {
    if (startUp) {
      await tester.pumpThrough(app.auth.init());
      app.http.requests.clear();
    }
    await _catchingSocketErrors(app, body);
    // Flutter looks for timers left running as soon as the test body ends, so
    // tearDown would be too late.
    await app._leave();
    await app._hangUp();
  } catch (_) {
    try {
      await app._leave();
    } catch (_) {
      // The first failure is the one worth reading.
    }
    rethrow;
  } finally {
    debugPrint = log;
  }
}

/// Runs [body], keeping failed socket connections out of the test's result.
///
/// The app handles those, but the socket package reports each one a second
/// time where nothing listens. On a phone that ends up in the crash reports.
Future<void> _catchingSocketErrors(
  TestApp app,
  Future<void> Function(TestApp app) body,
) {
  final test = Zone.current;
  return catchingUncaught(
    () => body(app),
    (error, stack) => error is WebSocketChannelException
        ? app.uncaught.add(error)
        : test.handleUncaughtError(error, stack),
  );
}

class TestApp {
  TestApp._(this.tester, this.phone, this.sockets, Map<String, dynamic> saved)
    : settings = SettingsStore.fromJson(saved) {
    http.dio.interceptors
      ..add(TwitchAuthInterceptor(auth))
      ..add(UnauthorizedInterceptor(auth));
    http.mock.onPost(
      'https://id.twitch.tv/oauth2/token',
      (server) => server.reply(200, {'access_token': 'FAKE-GUEST-TOKEN'}),
    );
    _answerWithNoEmotes();
  }

  /// Every chat asks these servers first. A test that has emotes or badges
  /// answers the same URL again.
  void _answerWithNoEmotes() {
    const twitch = 'https://api.twitch.tv/helix/chat';
    const bttv = 'https://api.betterttv.net/3/cached';
    const ffz = 'https://api.frankerfacez.com/v1';
    const sevenTV = 'https://7tv.io/v3';
    final answers = <Pattern, Object>{
      '$twitch/emotes/global': reply([]),
      '$twitch/emotes': reply([]),
      '$twitch/emotes/user': reply([]),
      '$twitch/badges/global': reply([]),
      '$twitch/badges': reply([]),
      '$bttv/emotes/global': <Object>[],
      '$bttv/badges': <Object>[],
      RegExp('^${RegExp.escape(bttv)}/users/twitch/'): {
        'channelEmotes': <Object>[],
        'sharedEmotes': <Object>[],
      },
      '$ffz/set/global': {'default_sets': <int>[], 'sets': <String, Object>{}},
      '$ffz/badges/ids': {'badges': <Object>[], 'users': <String, Object>{}},
      RegExp('^${RegExp.escape(ffz)}/room/id/'): {
        'room': {'set': 1},
        'sets': {
          '1': {'emoticons': <Object>[]},
        },
      },
      '$sevenTV/emote-sets/global': {'emotes': <Object>[]},
      RegExp('^${RegExp.escape(sevenTV)}/users/twitch/'): {
        'emote_set': {'id': 'emote-set-1', 'emotes': <Object>[]},
      },
    };
    answers.forEach((url, answer) {
      http.mock.onGet(url, (server) => server.reply(200, answer));
    });
  }

  final WidgetTester tester;
  final FakePhone phone;
  final FakeSockets sockets;
  final http = FakeHttp();

  final SettingsStore settings;
  late final twitchApi = TwitchApi(http.dio);
  late final bttvApi = BTTVApi(http.dio);
  late final ffzApi = FFZApi(http.dio);
  late final sevenTVApi = SevenTVApi(http.dio);
  late final twitchGqlApi = TwitchGqlApi(http.dio);
  late final auth = AuthStore(twitchApi: twitchApi);
  late final globalAssets = GlobalAssetsStore(
    twitchApi: twitchApi,
    bttvApi: bttvApi,
    ffzApi: ffzApi,
    sevenTVApi: sevenTVApi,
    now: tester.binding.clock.now,
  );

  /// Failed socket connections that nothing in the app handled.
  final uncaught = <WebSocketChannelException>[];

  final _closers = <void Function()>[];

  /// Runs [close] when the test ends, once the screen is gone. For a store the
  /// test made itself, like `app.onClose(videoStore.dispose)`.
  void onClose(void Function() close) => _closers.add(close);

  /// Signs in as [user] with `FAKE-TOKEN`, through the app's own sign-in. An
  /// [old] one is from before the app asked for the permission to see every
  /// emote. [withoutScope] is a permission this one doesn't have.
  Future<void> signIn({
    Json? user,
    List<Json> blocked = const [],
    bool moderator = false,
    bool old = false,
    List<String> moderates = const [],
    String? withoutScope,
  }) async {
    final me = user ?? userJson(id: '9001', name: 'Willow');
    http.mock
      ..onGet(
        'https://id.twitch.tv/oauth2/validate',
        (server) => server.reply(200, {
          'user_id': me['id'],
          'scopes': [
            for (final scope in twitchSignInScopes(
              extra: {if (moderator) TwitchFeature.moderatorTools},
            ))
              if (scope != withoutScope &&
                  (!old || !TwitchFeature.everyEmote.scopes.contains(scope)))
                scope,
          ],
        }),
      )
      ..onGet(
        'https://api.twitch.tv/helix/users',
        (server) => server.reply(200, reply([me])),
      )
      ..onGet(
        'https://api.twitch.tv/helix/users/blocks',
        (server) => server.reply(200, reply(blocked)),
      )
      ..onGet(
        'https://api.twitch.tv/helix/moderation/channels',
        (server) => server.reply(
          200,
          reply([
            for (final id in moderates) {'broadcaster_id': id},
          ]),
        ),
      );
    await tester.pumpThrough(auth.login(token: 'FAKE-TOKEN'));
    if (!auth.isLoggedIn) throw StateError('Signing in failed');
  }

  /// Opens the chat of a channel and closes it when the test ends. It is still
  /// connecting when this returns.
  ///
  /// Chat reads the clock that `pump` moves, or [now].
  ChatStore openChat({
    String channelId = '2002',
    String login = 'mapletree',
    String name = 'MapleTree',
    DateTime Function()? now,
  }) {
    final chat = makeChat(
      channelId: channelId,
      login: login,
      name: name,
      now: now,
    );
    onClose(chat.dispose);
    return chat;
  }

  /// Like [openChat], for a test that closes the chat itself.
  ChatStore makeChat({
    String channelId = '2002',
    String login = 'mapletree',
    String name = 'MapleTree',
    DateTime Function()? now,
  }) => ChatStore(
    twitchApi: twitchApi,
    auth: auth,
    settings: settings,
    channelId: channelId,
    channelName: login,
    displayName: name,
    now: now ?? tester.binding.clock.now,
    chatDetailsStore: ChatDetailsStore(
      twitchApi: twitchApi,
      channelName: login,
    ),
    assetsStore: ChatAssetsStore(
      twitchApi: twitchApi,
      bttvApi: bttvApi,
      ffzApi: ffzApi,
      sevenTVApi: sevenTVApi,
      globalAssetsStore: globalAssets,
    ),
  );

  /// Lets [time] go by with the chat connected. A plain `pump` of more than a
  /// minute drops the line, since the server never gets to answer its pings.
  Future<void> passTime(Duration time) async {
    const step = Duration(seconds: 30);
    for (var left = time; left > Duration.zero; left -= step) {
      await tester.pump(left < step ? left : step);
      for (final connection in [...sockets.chat.connections]) {
        if (connection.isOpen) await tester.pumpUntilCaughtUp(connection);
      }
    }
  }

  /// Shows [screen] in the app's real theme with its real stores.
  ///
  /// A piece of a screen needs a `Scaffold` around it, as it has in the app.
  /// [dark] is the phone's setting, which the app follows unless its own theme
  /// setting says otherwise.
  Future<void> show(
    Widget screen, {
    Size size = phonePortrait,
    bool dark = false,
    double textScale = 1,
    bool rightToLeft = false,
  }) async {
    await _setPhone(size: size, dark: dark, textScale: textScale);
    final themes = FrostyThemes(colorSchemeSeed: Color(settings.accentColor));
    await tester.pumpWidget(
      _withStores(
        MaterialApp(
          theme: themes.light,
          darkTheme: themes.dark,
          themeMode: switch (settings.themeType) {
            ThemeType.system => ThemeMode.system,
            ThemeType.light => ThemeMode.light,
            _ => ThemeMode.dark,
          },
          navigatorKey: navigatorKey,
          navigatorObservers: [
            FirebaseAnalyticsObserver(analytics: FirebaseAnalytics.instance),
          ],
          builder: (context, child) => buildWithLegacyMaterial(
            context,
            Directionality(
              textDirection: rightToLeft
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: StillPictures(child: child!),
            ),
          ),
          home: screen,
        ),
      ),
    );
  }

  /// Shows the whole app from its first screen, deep links included.
  Future<void> showWholeApp({
    bool firstRun = false,
    Size size = phonePortrait,
    bool dark = false,
    double textScale = 1,
  }) async {
    await _setPhone(size: size, dark: dark, textScale: textScale);
    await tester.pumpWidget(_withStores(MyApp(firstRun: firstRun)));
  }

  Future<void> _setPhone({
    required Size size,
    required bool dark,
    required double textScale,
  }) async {
    await tester.runAsync(loadAppFont);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    tester.platformDispatcher
      ..platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light
      ..textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
  }

  Widget _withStores(Widget child) => MultiProvider(
    providers: [
      Provider<AuthStore>.value(value: auth),
      Provider<SettingsStore>.value(value: settings),
      Provider<TwitchApi>.value(value: twitchApi),
      Provider<BTTVApi>.value(value: bttvApi),
      Provider<FFZApi>.value(value: ffzApi),
      Provider<SevenTVApi>.value(value: sevenTVApi),
      Provider<TwitchGqlApi>.value(value: twitchGqlApi),
      Provider<GlobalAssetsStore>.value(value: globalAssets),
    ],
    child: child,
  );

  Future<void> _leave() async {
    // The app remembers an open sign-in dialog across tests until it closes.
    navigatorKey.currentState?.popUntil((route) => route.isFirst);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    while (_closers.isNotEmpty) {
      _closers.removeLast()();
    }
  }

  Future<void> _hangUp() async {
    await tester.pumpUntil(
      () => [
        ...sockets.chat.connections,
        ...sockets.events.connections,
      ].every((connection) => !connection.isOpen),
      waitingFor: 'the app to hang up',
    );
    // Long enough for one-off timers to end, so what is left is a leak. The
    // longest is a socket's: a ping after a minute, then a minute for its pong.
    await tester.pump(const Duration(minutes: 3));
  }
}

extension PhoneButtons on WidgetTester {
  /// Puts Android's three buttons over the bottom of the app.
  void showNavigationBar() =>
      view.padding = const FakeViewPadding(bottom: navigationBar);

  /// Scrolls [list] to its end, and checks that [last] is there in full and
  /// not under the three buttons.
  Future<void> expectLastClearOfNavigationBar(
    Finder last, {
    required Finder list,
  }) async {
    await drag(list, const Offset(0, -9000));
    await pump(const Duration(seconds: 1));
    final screen = view.physicalSize.height / view.devicePixelRatio;
    expect(getRect(last).bottom, lessThanOrEqualTo(screen - navigationBar));
  }
}

extension Waiting on WidgetTester {
  /// Lets real sockets talk until [done], without moving the app's clock.
  ///
  /// Only needed for something that has to come from [FakeSockets]. For the
  /// app's own timers, `pump` past them.
  Future<void> pumpUntil(
    bool Function() done, {
    required String waitingFor,
  }) async {
    final patience = Stopwatch()..start();
    while (!done()) {
      if (patience.elapsed > const Duration(seconds: 20)) {
        throw TestFailure('Gave up waiting for $waitingFor');
      }
      await runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
      await pump(Duration.zero);
    }
  }

  /// Waits for [work], like an API call or a sign-in. A plain `await` would
  /// hang, since the app's clock only moves when pumped.
  Future<T> pumpThrough<T>(Future<T> work) async {
    var done = false;
    work.whenComplete(() => done = true).ignore();
    await pumpUntil(() => done, waitingFor: 'the app to finish its work');
    return work;
  }

  /// Waits until the app has handled every chat line sent so far. Use it
  /// before checking that something did not happen.
  Future<void> pumpUntilCaughtUp(FakeConnection chat) async {
    int pongs() =>
        chat.received.where((line) => line.startsWith('PONG')).length;
    final before = pongs();
    chat.send('PING :tmi.twitch.tv\r\n');
    await pumpUntil(
      () => pongs() > before || !chat.isOpen,
      waitingFor: 'the app to catch up',
    );
  }
}

var _fontLoaded = false;

/// Without the real font every letter is a square, and rows that fit on a
/// phone overflow.
Future<void> loadAppFont() async {
  if (_fontLoaded) return;
  _fontLoaded = true;
  final loader = FontLoader('Inter');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    final bytes = File('assets/fonts/Inter-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

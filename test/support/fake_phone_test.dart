import 'package:app_links/app_links.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/chat/stores/chat_tabs_store.dart';
import 'package:frosty/screens/channel/video/native_video.dart';
import 'package:frosty/screens/channel/video/native_video_store.dart';
import 'package:frosty/screens/channel/video/video.dart';
import 'package:frosty/screens/channel/video/video_store.dart';
import 'package:frosty/screens/onboarding/login_webview.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'fake_phone.dart';
import 'fake_player.dart';
import 'fake_web_view.dart';
import 'records.dart';
import 'test_app.dart';

void main() {
  testWidgets('signing in fills secure storage, signing out empties it', (
    tester,
  ) async {
    await withApp(tester, secureStorage: {'unrelated': 'kept'}, (app) async {
      final stored = app.phone.secureStorage.values;
      await app.signIn();
      expect(stored['user_token'], 'FAKE-TOKEN');

      app.http.mock.onPost(
        'https://id.twitch.tv/oauth2/revoke',
        (server) => server.reply(200, null),
      );
      await tester.pumpThrough(app.auth.logout());
      expect(stored.containsKey('user_token'), isFalse);
      expect(stored['unrelated'], 'kept');
    });
  });

  testWidgets('a locked keystore leaves the app signed out', (tester) async {
    await withApp(
      tester,
      startUp: false,
      secureStorage: {'user_token': 'FAKE-TOKEN'},
      (app) async {
        app.phone.secureStorage.failing = true;
        await tester.pumpThrough(app.auth.init());
        expect(app.auth.isLoggedIn, isFalse);
        expect(app.auth.token, 'FAKE-GUEST-TOKEN');
        // The app looks for the sign-in again until someone signs out.
        await tester.pumpThrough(app.auth.logout());
      },
    );
  });

  testWidgets('the sign-in page saves the web cookie', (tester) async {
    await withApp(tester, (app) async {
      await app.signIn();
      app.phone.cookies.twitchToken = 'FAKE-COOKIE';
      await app.show(const LoginWebView());
      expect(findWebView(), findsOneWidget);

      final page = app.phone.webViews.latest;
      expect(page.loaded.single.host, 'id.twitch.tv');
      expect(
        await page.navigate('https://www.twitch.tv/?no-reload=true'),
        isTrue,
      );
      await tester.pump();
      expect(app.phone.secureStorage.values['gql_token'], 'FAKE-COOKIE');
    });
  });

  testWidgets('the web player is set up again when its page reloads', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final video = VideoStore(
        userLogin: 'rowan',
        userId: '1001',
        twitchApi: app.twitchApi,
        authStore: app.auth,
        settingsStore: app.settings,
      );
      app.onClose(video.dispose);
      await app.show(Scaffold(body: Video(videoStore: video)));

      final page = app.phone.webViews.latest;
      final address = '${page.loaded.first}';
      page.loadPage(address);
      await tester.pump(const Duration(seconds: 1));
      final once = page.scripts.length;
      expect(once, isPositive);

      page.loadPage(address);
      await tester.pump(const Duration(seconds: 1));
      expect(page.scripts.length, greaterThan(once));
    });
  });

  testWidgets('an open channel keeps the screen awake', (tester) async {
    await withApp(tester, (app) async {
      final tabs = ChatTabsStore(
        twitchApi: app.twitchApi,
        bttvApi: app.bttvApi,
        ffzApi: app.ffzApi,
        sevenTVApi: app.sevenTVApi,
        authStore: app.auth,
        settingsStore: app.settings,
        globalAssetsStore: app.globalAssets,
        primaryChannelId: '2002',
        primaryChannelLogin: 'mapletree',
        primaryDisplayName: 'MapleTree',
      );
      await tester.pump();
      expect(app.phone.wakelock.isOn, isTrue);

      tabs.dispose();
      await tester.pump();
      expect(app.phone.wakelock.isOn, isFalse);
    });
  });

  testWidgets('the native player gets the stream and reports back', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      app.http.mock
        ..onGet(
          'https://api.twitch.tv/helix/streams',
          (server) => server.reply(200, reply([streamJson()])),
        )
        ..onPost(
          'https://gql.twitch.tv/gql',
          (server) => server.reply(200, {
            'data': {
              'streamPlaybackAccessToken': {
                'value': '{}',
                'signature': 'FAKE-SIGNATURE',
              },
            },
          }),
          data: Matchers.any,
        );
      final video = NativeVideoStore(
        userLogin: 'rowan',
        userId: '1001',
        displayName: 'Rowan',
        twitchApi: app.twitchApi,
        twitchGqlApi: app.twitchGqlApi,
        authStore: app.auth,
        settingsStore: app.settings,
      );
      app.onClose(video.dispose);
      await app.show(Scaffold(body: NativeVideo(nativeVideoStore: video)));

      final player = app.phone.player;
      await tester.pump(FakePlayer.startUp);
      player.report('isInitialized');
      await tester.pumpUntil(
        () => player.playing != null,
        waitingFor: 'the stream to load',
      );
      expect(player.playing, contains('/channel/hls/rowan.m3u8'));
      expect(player.playing, contains('FAKE-SIGNATURE'));

      expect(video.paused, isTrue);
      player.report('play');
      await tester.pump();
      expect(video.paused, isFalse);
    });
  });

  testWidgets('the rest of the phone answers and remembers', (tester) async {
    final phone = await fakePhone(preferences: {'first_run': false});

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getBool('first_run'), isFalse);
    expect((await PackageInfo.fromPlatform()).version, '5.2.0');

    await launchUrl(Uri.parse('https://example.com/'));
    expect(phone.links.opened.single.url, 'https://example.com/');

    // Android and iOS both hand over the starting link twice.
    phone.links.startedFrom = 'https://twitch.tv/rowan';
    final links = AppLinks();
    expect(
      await links.uriLinkStream.first,
      Uri.parse('https://twitch.tv/rowan'),
    );
    expect(await links.getInitialLink(), Uri.parse('https://twitch.tv/rowan'));

    await Clipboard.setData(const ClipboardData(text: 'copied'));
    expect(phone.system.clipboard, 'copied');
    await HapticFeedback.lightImpact();
    expect(phone.system.haptics, ['lightImpact']);
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    expect(phone.system.allowedOrientations, ['portraitUp']);

    await FirebaseCrashlytics.instance.recordError(
      StateError('Boom'),
      null,
      reason: 'a test',
    );
    final report = phone.firebase.errors.single;
    expect(report.error, contains('Boom'));
    expect((report.reason, report.fatal), ('a test', false));
  });
}

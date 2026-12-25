import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/screens/onboarding/onboarding_intro.dart';
import 'package:frosty/screens/settings/other_settings.dart';
import 'package:frosty/widgets/profile_picture.dart';
import 'package:material_ui/material_ui.dart';

import 'records.dart';
import 'test_app.dart';

void main() {
  testWidgets('a screen shows on a phone, light and upright by default', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await app.show(
        Scaffold(body: OtherSettings(settingsStore: app.settings)),
      );
      final context = tester.element(find.text('Release notes'));
      expect(MediaQuery.sizeOf(context), phonePortrait);
      expect(Theme.of(context).brightness, Brightness.light);
      expect(MediaQuery.textScalerOf(context).scale(10), 10);
      expect(Directionality.of(context), TextDirection.ltr);
    });
  });

  testWidgets('a screen can be sideways, dark, large and right to left', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await app.show(
        Scaffold(
          body: SingleChildScrollView(
            child: OtherSettings(settingsStore: app.settings),
          ),
        ),
        size: phoneLandscape,
        dark: true,
        textScale: 2,
        rightToLeft: true,
      );
      final context = tester.element(find.text('Release notes'));
      expect(MediaQuery.sizeOf(context), phoneLandscape);
      expect(Theme.of(context).brightness, Brightness.dark);
      expect(MediaQuery.textScalerOf(context).scale(10), 20);
      expect(Directionality.of(context), TextDirection.rtl);
    });
  });

  testWidgets('saved settings are in place, and a request that nobody answers '
      'fails', (tester) async {
    await withApp(tester, settings: {'chatDelay': 5.0}, (app) async {
      expect(app.settings.chatDelay, 5);
      await expectLater(
        tester.pumpThrough(app.twitchApi.getTopStreams()),
        throwsA(anything),
      );
      expect(
        app.http.requestsTo('https://api.twitch.tv/helix/streams'),
        hasLength(1),
      );
    });
  });

  testWidgets('the saved theme wins over the phone', (tester) async {
    await withApp(tester, settings: {'themeType': 'dark'}, (app) async {
      await app.show(const Scaffold(body: Text('Hello')));
      expect(
        Theme.of(tester.element(find.text('Hello'))).brightness,
        Brightness.dark,
      );
    });
  });

  testWidgets('without a network the app says so', (tester) async {
    await withApp(tester, (app) async {
      app.http.offline = true;
      await expectLater(
        tester.pumpThrough(app.twitchApi.getTopStreams()),
        throwsA(isA<NetworkException>()),
      );
    });
  });

  testWidgets('a picture loads without failing the test', (tester) async {
    await withApp(tester, (app) async {
      app.http.mock.onGet(
        'https://api.twitch.tv/helix/users',
        (server) => server.reply(200, reply([userJson(name: 'Picture')])),
      );
      await app.show(
        const Scaffold(body: ProfilePicture(userLogin: 'picture')),
      );
      await tester.pumpUntil(
        () => tester
            .widgetList<RawImage>(find.byType(RawImage))
            .any((picture) => picture.image != null),
        waitingFor: 'the picture',
      );
    });
  });

  // Twice, since the app once kept the first dialog in mind.
  for (final time in ['once', 'twice']) {
    testWidgets('an expired session asks to sign in, $time', (tester) async {
      await withApp(tester, (app) async {
        await app.signIn();
        for (final address in [
          'https://api.twitch.tv/helix/streams',
          'https://id.twitch.tv/oauth2/validate',
        ]) {
          app.http.mock.onGet(
            address,
            (server) => server.reply(401, {'message': 'expired'}),
          );
        }
        await app.show(const Scaffold());
        await expectLater(
          tester.pumpThrough(app.twitchApi.getTopStreams()),
          throwsA(anything),
        );
        await tester.pumpAndSettle();
        expect(find.text('Twitch ended your login'), findsOneWidget);
      });
    });
  }

  testWidgets('the whole app starts at its first screen', (tester) async {
    await withApp(tester, (app) async {
      await app.showWholeApp(firstRun: true);
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingIntro), findsOneWidget);
    });
  });
}

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/onboarding/onboarding_intro.dart';
import 'package:frosty/screens/onboarding/onboarding_setup.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_web_view.dart';
import '../../support/test_app.dart';

Future<bool?> _isFirstRun() async =>
    (await SharedPreferences.getInstance()).getBool('first_run');

void main() {
  testWidgets('the first run goes from hello to the app without an account', (
    tester,
  ) async {
    await withApp(
      tester,
      // Keeps the release notes from covering the home page.
      preferences: {'last_shown_version': '5.2.0'},
      (app) async {
        Future<void> tap(String text) async {
          await tester.tap(find.text(text));
          await tester.pumpAndSettle();
        }

        await app.show(const OnboardingIntro());
        await tester.pumpAndSettle();
        expect(find.text('Frosty'), findsOneWidget);
        expect(find.textContaining('7TV'), findsOneWidget);
        expect(find.text('v5.2.0 (70)'), findsOneWidget);
        expect(app.phone.system.allowedOrientations, [
          'portraitUp',
          'portraitDown',
        ]);

        await tap('Next');
        expect(find.text('Connect with Twitch'), findsOneWidget);

        await tap('Skip');
        expect(find.text('Setup'), findsOneWidget);
        expect(findWebView(), findsNothing);

        // Quitting here starts over next time.
        expect(await _isFirstRun(), isNull);

        await tap('Next');
        expect(find.text('Welcome!'), findsOneWidget);
        expect(find.textContaining('GitHub'), findsOneWidget);
        expect(await _isFirstRun(), isFalse);

        await tap("Let's go!");
        expect(find.text('Top'), findsWidgets);
        expect(find.text('Following'), findsNothing);
        expect(app.phone.system.allowedOrientations, isEmpty);

        // Going back leaves the app instead of returning to the first run.
        final navigator = tester.state<NavigatorState>(find.byType(Navigator));
        expect(navigator.canPop(), isFalse);
      },
    );
  });

  testWidgets('every step before the last can go back', (tester) async {
    await withApp(tester, (app) async {
      await app.show(const OnboardingIntro());
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Log in'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Frosty'), findsOneWidget);
    });
  });

  testWidgets('setup changes the real settings', (tester) async {
    await withApp(tester, (app) async {
      await app.show(const OnboardingSetup());

      await tester.tap(find.text('Dark'));
      await tester.tap(find.text('Show historical recent messages'));
      await tester.pump();

      expect(app.settings.themeType, ThemeType.dark);
      expect(app.settings.showRecentMessages, isTrue);
      expect(app.phone.firebase.collecting, isEmpty);
    });
  });

  testWidgets('sharing crash logs can be turned off and on at once', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await app.show(const OnboardingSetup());

      for (final sharing in [false, true]) {
        await tester.tap(find.text('Share crash logs and analytics'));
        await tester.pump();
        expect(app.settings.shareCrashLogsAndAnalytics, sharing);
        expect(app.phone.firebase.collecting, {
          'crashlytics': sharing,
          'analytics': sharing,
          'performance': sharing,
        });
      }
    });
  });

  for (final external in [false, true]) {
    testWidgets(
      'the recent messages link opens ${external ? 'in the browser' : 'inside the app'}',
      (tester) async {
        await withApp(tester, settings: {'launchUrlExternal': external}, (
          app,
        ) async {
          await app.show(const OnboardingSetup());

          final text = tester.widget<RichText>(
            find.textContaining('robotty.de', findRichText: true),
          );
          text.text.visitChildren((span) {
            if (span is TextSpan) {
              (span.recognizer as TapGestureRecognizer?)?.onTap?.call();
            }
            return true;
          });
          await tester.pump();

          expect(app.phone.links.opened, [
            (url: 'https://recent-messages.robotty.de/', inApp: !external),
          ]);
        });
      },
    );
  }
}

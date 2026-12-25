import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/constants.dart';
import 'package:frosty/screens/onboarding/login_webview.dart';
import 'package:frosty/screens/onboarding/onboarding_login.dart';
import 'package:frosty/screens/settings/account/widgets/profile_card.dart';
import 'package:frosty/utils/twitch_oauth_scopes.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/cases.dart';
import '../../support/fake_web_view.dart';
import '../../support/test_app.dart';
import '../settings/stores/fake_twitch.dart';

void main() {
  runWidgetCases('sign-in/login-page', (tester, c) async {
    final given = c.given as Map<String, dynamic>;
    await withApp(
      tester,
      startUp: false,
      secureStorage: Map.from(given['saved'] as Map),
      (app) async {
        FakeTwitch(app.http, accounts: given['tokens'] as Map<String, dynamic>);
        await tester.pumpThrough(app.auth.init());
        app.phone.cookies.twitchToken = given['webCookie'] as String?;

        switch (given['from']) {
          case 'settings':
            await app.show(
              Scaffold(
                body: Column(
                  children: [
                    ProfileCard(authStore: app.auth),
                    // Someone signed in gets here from a dialog instead.
                    Builder(
                      builder: (context) => TextButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const LoginWebView(),
                          ),
                        ),
                        child: const Text('Log in again'),
                      ),
                    ),
                  ],
                ),
              ),
            );
            await tester.pumpAndSettle();
            await tester.tap(
              find.text(app.auth.isLoggedIn ? 'Log in again' : 'Anonymous'),
            );
          case 'first run':
            await app.show(const OnboardingLogin());
            await tester.tap(find.text('Connect with Twitch'));
          case 'moderator tools':
            await app.show(const SizedBox());
            openAllowFeature(app.auth, TwitchFeature.moderatorTools);
          case 'emotes':
            await app.show(const Text('Chat'));
            openAllowFeature(app.auth, TwitchFeature.everyEmote);
        }
        await tester.pumpAndSettle();
        expect(findWebView(), findsOneWidget);

        final page = app.phone.webViews.latest;
        for (final step in c.when.cast<Map<String, dynamic>>()) {
          switch (step) {
            case {'page': final String url}:
              // The page is never stopped, or Twitch's own login would break.
              expect(await page.navigate(url), isTrue);
            case {'person': 'goes back'}:
              await tester.pageBack();
            default:
              throw ArgumentError('Unknown step $step');
          }
          await tester.pumpAndSettle();
        }

        final opened = page.loaded.single;
        expect(opened.queryParameters['client_id'], clientId);
        final now = {
          'opens': {
            'address': '$opened'.split('?').first,
            'asks': {...opened.queryParameters}..remove('client_id'),
          },
          'permissionsAsked': opened.queryParameters['scope'],
          'signedIn': app.auth.isLoggedIn,
          'webSession': app.auth.gqlToken,
          'saved': app.phone.secureStorage.values,
          'pageOpen': findWebView().evaluate().isNotEmpty,
        };
        final then = {...c.then as Map<String, dynamic>};
        if (then.remove('shows') case final String text) {
          expect(find.text(text), findsOneWidget);
        }
        expect(then.keys, everyElement(isIn(now.keys)));
        expect({for (final key in then.keys) key: now[key]}, then);
      },
    );
  });

  runWidgetCases('sign-in/browser-name', (tester, c) async {
    await withApp(tester, (app) async {
      await app.show(const LoginWebView());
      final page = app.phone.webViews.latest..phoneUserAgent = c.given['phone'];
      expect(page.userAgent, isNull, reason: 'Twitch comes first');

      final seen = <String?>[];
      for (final step in c.when) {
        expect(await page.navigate(step['opens']), isTrue);
        seen.add(await page.getUserAgent());
      }
      expect({'seen': seen}, c.then);
    });
  });

  testWidgets(
    'a page that fails to load or to take the banner fix stays open',
    (tester) async {
      await withApp(tester, (app) async {
        await app.show(const LoginWebView());
        final page = app.phone.webViews.latest
          ..loadPage('https://www.twitch.tv/login');
        expect(page.scripts, hasLength(1));

        page
          ..scriptError = StateError('FAKE-SCRIPT-FAILURE')
          ..loadPage('https://www.twitch.tv/login')
          ..failPage('FAKE-PAGE-FAILURE');
        await tester.pumpAndSettle();
        expect(findWebView(), findsOneWidget);
      });
    },
  );

  testWidgets('help explains how to get past the cookie banner', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await app.show(const LoginWebView());
      await tester.tap(find.byIcon(Icons.help_rounded));
      await tester.pumpAndSettle();
      expect(
        find.text('Workaround for the Twitch cookie banner'),
        findsOneWidget,
      );
      expect(
        find.textContaining('navigating until you reach the Twitch home page'),
        findsOneWidget,
      );

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(
        find.text('Workaround for the Twitch cookie banner'),
        findsNothing,
      );
      expect(app.phone.webViews.all, hasLength(1));
    });
  });
}

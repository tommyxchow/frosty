import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/settings/account/widgets/profile_card.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/fake_web_view.dart';
import '../../../support/test_app.dart';
import '../stores/fake_twitch.dart';

void main() {
  const willow = {
    'FAKE-WILLOW': {
      'id': '9001',
      'name': 'Willow',
      'permissions': ['chat:read'],
    },
    'FAKE-GUEST': <String, dynamic>{},
  };

  /// Shows the account row of someone who opened the app with [saved].
  Future<void> withCard(
    WidgetTester tester,
    Map<String, String> saved,
    Future<void> Function(TestApp app, FakeTwitch twitch) body, {
    bool offline = false,
  }) => withApp(tester, startUp: false, secureStorage: saved, (app) async {
    final twitch = FakeTwitch(app.http, accounts: willow)..offline = offline;
    await tester.pumpThrough(app.auth.init());
    await app.show(Scaffold(body: ProfileCard(authStore: app.auth)));
    await tester.pumpAndSettle();
    await body(app, twitch);
  });

  testWidgets('a guest is offered to log in, on Twitch\'s page', (
    tester,
  ) async {
    await withCard(tester, {'default_token': 'FAKE-GUEST'}, (app, _) async {
      expect(find.text('Not logged in'), findsOneWidget);
      expect(
        find.text('Log in to chat and see the channels you follow.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Not logged in'));
      await tester.pumpAndSettle();
      expect(find.text('Log in with Twitch'), findsOneWidget);
      expect(findWebView(), findsOneWidget);
    });
  });

  testWidgets('a guest can hold the row to sign in with a copied token', (
    tester,
  ) async {
    await withCard(tester, {'default_token': 'FAKE-GUEST'}, (
      app,
      twitch,
    ) async {
      twitch.asked.clear();
      await tester.longPress(find.text('Not logged in'));
      await tester.pumpAndSettle();
      expect(twitch.asked, isEmpty, reason: 'nothing was copied yet');

      app.phone.system.clipboard = 'FAKE-WILLOW';
      await tester.longPress(find.text('Not logged in'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Willow'), findsOneWidget);
      expect(find.text('Not logged in'), findsNothing);
    });
  });

  testWidgets('a connection problem hides the account until Try again works', (
    tester,
  ) async {
    await withCard(tester, {'default_token': 'FAKE-GUEST'}, offline: true, (
      app,
      twitch,
    ) async {
      expect(find.text("Couldn't get an answer from Twitch"), findsOneWidget);
      expect(find.text('Not logged in'), findsNothing);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't get an answer from Twitch"), findsOneWidget);

      twitch.offline = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't get an answer from Twitch"), findsNothing);
      expect(find.text('Not logged in'), findsOneWidget);
    });
  });

  testWidgets('someone signed in sees their name and opens their account', (
    tester,
  ) async {
    await withCard(tester, {'user_token': 'FAKE-WILLOW'}, (app, _) async {
      await tester.tap(find.textContaining('Willow'));
      await tester.pumpAndSettle();

      expect(find.text('My channel'), findsOneWidget);
      expect(find.text('Blocked users'), findsOneWidget);
      expect(find.text('Log out'), findsOneWidget);
    });
  });

  testWidgets('a linked web session is explained', (tester) async {
    await withCard(
      tester,
      {'user_token': 'FAKE-WILLOW', 'gql_token': 'FAKE-WEB'},
      (app, _) async {
        await tester.tap(find.byIcon(Icons.check_circle_outline_rounded));
        await tester.pumpAndSettle();
        expect(find.text('Ads and subscriptions'), findsOneWidget);
        expect(
          find.textContaining("Frosty's player is logged in to Twitch too"),
          findsOneWidget,
        );
        expect(find.text('Log in'), findsNothing);

        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Ads and subscriptions'), findsNothing);
        expect(find.text('My channel'), findsNothing);
      },
    );
  });

  testWidgets('a missing web session offers to log in again', (tester) async {
    await withCard(tester, {'user_token': 'FAKE-WILLOW'}, (app, _) async {
      Future<void> askAndTap(String answer) async {
        await tester.tap(find.byIcon(Icons.info_outline_rounded));
        await tester.pumpAndSettle();
        expect(
          find.textContaining("Frosty's player isn't logged in to Twitch"),
          findsOneWidget,
        );
        await tester.tap(find.text(answer));
        await tester.pumpAndSettle();
        expect(find.text('Ads and subscriptions'), findsNothing);
      }

      await askAndTap('Cancel');
      expect(findWebView(), findsNothing);
      expect(find.textContaining('Willow'), findsOneWidget);

      await askAndTap('Log in');
      expect(findWebView(), findsOneWidget);
    });
  });

  testWidgets('the web session mark follows the session', (tester) async {
    await withCard(
      tester,
      {'user_token': 'FAKE-WILLOW', 'gql_token': 'FAKE-WEB'},
      (app, _) async {
        await tester.pumpThrough(app.auth.invalidateGqlToken());
        await tester.pump();
        expect(find.byIcon(Icons.check_circle_outline_rounded), findsNothing);
        expect(find.byIcon(Icons.info_outline_rounded), findsOneWidget);
      },
    );
  });
}

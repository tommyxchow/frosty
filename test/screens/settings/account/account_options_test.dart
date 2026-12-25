import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/channel.dart';
import 'package:frosty/screens/settings/account/widgets/profile_card.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/records.dart';
import '../../../support/test_app.dart';

void main() {
  /// Opens the account sheet of someone signed in, from the account row.
  Future<void> withSheet(
    WidgetTester tester,
    Future<void> Function(TestApp app) body,
  ) => withApp(
    tester,
    startUp: false,
    secureStorage: {'default_token': 'FAKE-GUEST'},
    (app) async {
      await app.signIn(
        user: userJson(id: '9001', name: 'Willow'),
        blocked: [
          {
            'user_id': '3001',
            'user_login': 'bramble',
            'display_name': 'Bramble',
          },
        ],
      );
      await app.show(Scaffold(body: ProfileCard(authStore: app.auth)));
      await tester.tap(find.textContaining('Willow'));
      await tester.pumpAndSettle();
      await body(app);
    },
  );

  testWidgets('logging out asks first, and Cancel keeps the person', (
    tester,
  ) async {
    await withSheet(tester, (app) async {
      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();
      expect(find.text('Are you sure you want to log out?'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Are you sure you want to log out?'), findsNothing);
      expect(find.text('Blocked users'), findsOneWidget);
      expect(app.auth.isLoggedIn, isTrue);
    });
  });

  testWidgets('logging out closes the account and shows a guest', (
    tester,
  ) async {
    await withSheet(tester, (app) async {
      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
      await tester.pumpAndSettle();

      expect(find.text('Not logged in'), findsOneWidget);
      expect(find.text('Blocked users'), findsNothing);
      expect(app.phone.secureStorage.values, {
        'default_token': 'FAKE-GUEST',
        'last_user_id': '9001',
      });
    });
  });

  testWidgets('blocked users opens the list', (tester) async {
    await withSheet(tester, (app) async {
      await tester.tap(find.text('Blocked users'));
      await tester.pumpAndSettle();
      expect(find.text('Bramble'), findsOneWidget);
    });
  });

  testWidgets('my channel opens the person\'s own channel', (tester) async {
    await withSheet(tester, (app) async {
      await tester.tap(find.text('My channel'));
      // The channel keeps moving, so it never settles.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      final channel = tester.widget<VideoChat>(find.byType(VideoChat));
      expect(
        [channel.userId, channel.userLogin, channel.userName],
        ['9001', 'willow', 'Willow'],
      );
    });
  });
}

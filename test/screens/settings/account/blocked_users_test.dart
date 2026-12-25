import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/settings/account/blocked_users.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/records.dart';
import '../../../support/test_app.dart';
import '../stores/fake_twitch.dart';

void main() {
  Future<void> withList(
    WidgetTester tester,
    List<List<Json>> pages,
    Future<void> Function(TestApp app, FakeTwitch twitch) body,
  ) => withApp(
    tester,
    startUp: false,
    secureStorage: {'user_token': 'FAKE-WILLOW'},
    (app) async {
      final twitch = FakeTwitch(
        app.http,
        accounts: {
          'FAKE-WILLOW': {
            'id': '9001',
            'name': 'Willow',
            'permissions': <String>[],
          },
        },
        blockedPages: pages,
        people: {
          '3002': {'name': 'Moss', 'login': 'moss'},
        },
      );
      await tester.pumpThrough(app.auth.init());
      await app.show(Scaffold(body: BlockedUsers(authStore: app.auth)));
      await tester.pumpAndSettle();
      twitch.asked.clear();
      await body(app, twitch);
    },
  );

  testWidgets('nobody blocked says so', (tester) async {
    await withList(tester, [], (app, _) async {
      expect(find.text('No blocked users'), findsOneWidget);
    });
  });

  testWidgets('a name in other letters is listed with the login', (
    tester,
  ) async {
    await withList(
      tester,
      [
        [
          FakeTwitch.blocked(id: '3002', name: 'コケ', login: 'moss'),
          FakeTwitch.blocked(id: '3001', name: 'Bramble'),
        ],
      ],
      (app, _) async {
        expect(find.text('Bramble'), findsOneWidget);
        expect(find.text('コケ (moss)'), findsOneWidget);
        expect(find.text('Unblock'), findsNWidgets(2));
      },
    );
  });

  testWidgets('the last person is clear of the navigation bar', (tester) async {
    tester.showNavigationBar();
    await withList(
      tester,
      [
        [
          for (var i = 10; i < 40; i++)
            FakeTwitch.blocked(id: '30$i', name: 'Leaf$i'),
        ],
      ],
      (_, _) => tester.expectLastClearOfNavigationBar(
        find.widgetWithText(ListTile, 'Leaf39'),
        list: find.byType(ListView),
      ),
    );
  });

  testWidgets('pulling a long list down loads it again', (tester) async {
    await withList(
      tester,
      [
        [
          for (var i = 10; i < 40; i++)
            FakeTwitch.blocked(id: '30$i', name: 'Leaf$i'),
        ],
      ],
      (app, twitch) async {
        await tester.fling(find.text('Leaf10'), const Offset(0, 400), 1000);
        await tester.pumpAndSettle();
        expect(twitch.asked, ['GET /users/blocks as FAKE-WILLOW']);
        expect(app.phone.system.haptics, ['lightImpact']);
      },
    );
  });

  for (final (what, page, shown) in [
    ('an empty list', <Json>[], 'No blocked users'),
    (
      'a short list',
      [FakeTwitch.blocked(id: '3001', name: 'Bramble')],
      'Bramble',
    ),
  ]) {
    testWidgets('pulling $what down loads it again', (tester) async {
      await withList(tester, [page], (app, twitch) async {
        await tester.fling(find.text(shown), const Offset(0, 400), 1000);
        await tester.pumpAndSettle();
        expect(twitch.asked, ['GET /users/blocks as FAKE-WILLOW']);
      });
    });

    testWidgets('pulling $what down with no connection says so', (
      tester,
    ) async {
      await withList(tester, [page], (app, twitch) async {
        twitch.offline = true;
        await tester.fling(find.text(shown), const Offset(0, 400), 1000);
        await tester.pumpAndSettle();
        expect(find.text("Couldn't load your blocked users"), findsOneWidget);
        expect(find.text(shown), findsOneWidget);
      });
    });
  }

  testWidgets('unblocking asks first, then takes the person off the list', (
    tester,
  ) async {
    await withList(
      tester,
      [
        [FakeTwitch.blocked(id: '3001', name: 'Bramble')],
      ],
      (app, twitch) async {
        await tester.tap(find.text('Unblock'));
        await tester.pumpAndSettle();
        expect(
          find.text('Are you sure you want to unblock "Bramble"?'),
          findsOneWidget,
        );

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(twitch.asked, isEmpty);
        expect(find.text('Bramble'), findsOneWidget);

        await tester.tap(find.text('Unblock'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Yes'));
        await tester.pumpAndSettle();
        expect(find.text('Bramble'), findsNothing);
        expect(find.text('No blocked users'), findsOneWidget);
      },
    );
  });

  testWidgets('blocking someone asks first and says what it hides', (
    tester,
  ) async {
    await withList(tester, [], (app, twitch) async {
      final context = tester.element(find.byType(BlockedUsers));
      for (final answer in ['Cancel', 'Yes']) {
        app.auth
            .showBlockDialog(context, targetUser: 'Moss', targetUserId: '3002')
            .ignore();
        await tester.pumpAndSettle();
        expect(find.text('Block'), findsOneWidget);
        expect(
          find.text(
            'Are you sure you want to block "Moss"? This will remove them '
            'from channel lists, search results, and chat messages.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text(answer));
        await tester.pumpAndSettle();

        expect(find.text('Block'), findsNothing);
        expect(
          find.text('Moss'),
          answer == 'Yes' ? findsOneWidget : findsNothing,
        );
      }
      expect(twitch.asked, [
        'PUT /users/blocks?target_user_id=3002 as FAKE-WILLOW',
        'GET /users as FAKE-WILLOW',
      ]);
    });
  });
}

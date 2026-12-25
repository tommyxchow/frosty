import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/widgets/user_actions_modal.dart';
import 'package:material_ui/material_ui.dart';

import '../screens/channel/chat/chat_screen.dart';

const _blocksUrl = 'https://api.twitch.tv/helix/users/blocks';

const Json _blockedRowan = {
  'user_id': '1001',
  'user_login': 'rowan',
  'display_name': 'Rowan',
};

/// The menu about Rowan, opened from a button the way the app's lists do.
Future<void> _withMenu(
  WidgetTester tester,
  Future<void> Function(TestApp app) body, {
  Map<String, dynamic> settings = const {},
  List<Json> blocked = const [],
  bool signedIn = true,
}) => withApp(tester, settings: settings, (app) async {
  if (signedIn) await app.signIn(blocked: blocked);
  await app.show(
    Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            builder: (_) => UserActionsModal(
              authStore: app.auth,
              name: 'Rowan',
              userLogin: 'rowan',
              userId: '1001',
              showPinOption: true,
              isPinned: app.settings.pinnedChannelIds.contains('1001'),
            ),
          ),
          child: const Text('Open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  await body(app);
});

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a channel can be pinned and unpinned', (tester) async {
    await _withMenu(
      tester,
      settings: {
        'pinnedChannelIds': ['1002'],
      },
      (app) async {
        await _tap(tester, 'Pin Rowan');
        expect(app.settings.pinnedChannelIds, ['1002', '1001']);
        expect(find.text('Pin Rowan'), findsNothing, reason: 'the menu closes');

        await _tap(tester, 'Open');
        await _tap(tester, 'Unpin Rowan');
        expect(app.settings.pinnedChannelIds, ['1002']);
        expect(find.text('Unpin Rowan'), findsNothing);
      },
    );
  });

  testWidgets('blocking asks first', (tester) async {
    await _withMenu(tester, (app) async {
      await _tap(tester, 'Block Rowan');
      expect(
        find.text(
          'Are you sure you want to block "Rowan"? This will remove them from '
          'channel lists, search results, and chat messages.',
        ),
        findsOneWidget,
      );
      final asked = app.http.requestsTo(_blocksUrl).length;
      await _tap(tester, 'Cancel');
      expect(app.http.requestsTo(_blocksUrl), hasLength(asked));
      expect(app.auth.user.blockedUsers, isEmpty);
      expect(find.text('Block Rowan'), findsNothing, reason: 'both close');
    });
  });

  testWidgets('someone can be blocked', (tester) async {
    await _withMenu(tester, (app) async {
      app.http.mock.onPut(_blocksUrl, (server) => server.reply(204, null));
      await _tap(tester, 'Block Rowan');
      await _tap(tester, 'Yes');
      final request = app.http.requestsTo(_blocksUrl).last;
      expect(request.method, 'PUT');
      expect(request.uri.queryParameters, {'target_user_id': '1001'});
      expect(app.auth.user.blockedUsers.single.userId, '1001');
      expect(find.text('Block Rowan'), findsNothing);
    });
  });

  testWidgets('a block Twitch refuses changes nothing', (tester) async {
    await _withMenu(tester, (app) async {
      app.http.mock.onPut(_blocksUrl, (server) => server.reply(500, null));
      await _tap(tester, 'Block Rowan');
      await _tap(tester, 'Yes');
      expect(app.http.requestsTo(_blocksUrl).last.method, 'PUT');
      expect(app.auth.user.blockedUsers, isEmpty);
    });
  });

  testWidgets('someone blocked can be unblocked', (tester) async {
    await _withMenu(tester, blocked: [_blockedRowan], (app) async {
      expect(app.auth.user.blockedUsers.single.userId, '1001');
      app.http.mock
        ..onDelete(_blocksUrl, (server) => server.reply(204, null))
        ..onGet(_blocksUrl, (server) => server.reply(200, reply([])));
      await tester.tap(find.byIcon(Icons.block_rounded));
      await tester.pumpAndSettle();
      expect(
        find.text('Are you sure you want to unblock "Rowan"?'),
        findsOneWidget,
      );
      await _tap(tester, 'Yes');
      expect(app.auth.user.blockedUsers, isEmpty);
    });
  });

  runWidgetCase(
    'chat-screen/known-bugs',
    'the menu offers to block someone who is blocked already',
    (tester, c) async {
      await _withMenu(tester, blocked: [_blockedRowan], (app) async {
        expect(find.text('Unblock Rowan'), findsNothing);
        await _tap(tester, 'Block Rowan');
        expect(
          find.text('Are you sure you want to unblock "Rowan"?'),
          findsOneWidget,
        );
      });
    },
  );

  testWidgets("reporting opens Twitch's page about the person", (tester) async {
    await _withMenu(tester, (app) async {
      await _tap(tester, 'Report Rowan');
      expect(app.phone.webViews.latest.loaded, [
        Uri.parse('https://www.twitch.tv/rowan/report'),
      ]);
      expect(findWebView(), findsOneWidget);
      expect(find.text('Report Rowan'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(findWebView(), findsNothing);
    });
  });

  testWidgets('signed out, there is nothing about blocking', (tester) async {
    await _withMenu(tester, signedIn: false, (app) async {
      expect(find.text('Block Rowan'), findsNothing);
      expect(find.text('Report Rowan'), findsOneWidget);
      expect(find.text('Pin Rowan'), findsOneWidget);
    });
  });

  group('in chat', () {
    /// Blocks Rowan from chat, and returns what they are seen writing next.
    Future<List<List<String>>> writesAfterBlocking(
      ChatScreen screen,
      String line,
    ) async {
      screen.app.http.mock.onPut(
        _blocksUrl,
        (server) => server.reply(204, null),
      );
      await screen.receive([line]);
      await screen.openPersonMenu('owan');
      await screen.tap(find.textContaining('Block '));
      await screen.tap(find.text('Yes'));
      await screen.tapAway();
      await screen.receive([line.replaceFirst('Good morning', 'Still here')]);
      return [
        for (final lines in screen.messages)
          if (lines.last.contains('Still here')) lines,
      ];
    }

    testWidgets('someone blocked is no longer seen', (tester) async {
      await withChat(tester, (screen) async {
        final line = chatLine('Good morning', from: 'rowan');
        expect(await writesAfterBlocking(screen, line), isEmpty);
      });
    });

    testWidgets('someone blocked whose name has a capital is still seen', (
      tester,
    ) async {
      await withChat(tester, (screen) async {
        // A bug: chat/blocked_people.json has it, as "someone blocked while
        // watching still shows".
        expect(
          await writesAfterBlocking(screen, chatLine('Good morning')),
          hasLength(1),
        );
      });
    });
  });
}

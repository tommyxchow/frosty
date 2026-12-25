import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_user_modal.dart';
import 'package:frosty/screens/channel/chat/widgets/reply_thread.dart';

import '../chat_screen.dart';

/// What the sheet about a person shows, top to bottom.
List<String> _sheet() => linesIn(find.byType(ChatUserModal));

void main() {
  testWidgets('the sheet lists what the person wrote, with the time', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await screen.receive([
        chatLine('Good morning'),
        chatLine('Hello', from: 'Fern', id: 'message-2'),
        chatLine('How are you?', id: 'message-3'),
      ]);
      await screen.tapText('Rowan', within: screen.messageFinders.last);

      final [name, ...said] = _sheet();
      expect(name, 'Rowan');
      // The list is built from the bottom, the newest message first.
      expect(said, [
        matches(r'^\d+:\d\d.* Rowan: How are you\?$'),
        matches(r'^\d+:\d\d.* Rowan: Good morning$'),
      ]);

      await screen.receive([
        chatLine('Bye', id: 'message-4'),
        chatLine('Bye', from: 'Fern', id: 'message-5'),
      ]);
      expect(_sheet(), hasLength(4));
      expect(_sheet()[1], endsWith('Rowan: Bye'));
    });
  });

  testWidgets('a name in other letters is shown with the login', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await screen.receive([
        chatLine('hi', from: 'rowan', tags: {'display-name': 'ナナカマド'}),
      ]);
      await screen.tapText('ナナカマド');
      expect(_sheet().first, 'ナナカマド (rowan)');
    });
  });

  testWidgets('someone looked up who has not written has no messages', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      screen.knows(userJson(id: '1002', name: 'Fern'));
      await screen.receive([chatLine('hi @fern')]);
      await screen.tapText('@fern');
      expect(_sheet(), ['Fern', 'No recent messages']);
    });
  });

  testWidgets('names and replies inside the sheet open nothing', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      screen.knows(userJson(id: '1002', name: 'Fern'));
      await screen.receive([
        chatLine(
          '@Ivy hi @fern',
          tags: {
            'reply-parent-msg-id': 'message-0',
            'reply-parent-display-name': 'Ivy',
            'reply-parent-user-login': 'ivy',
            'reply-parent-msg-body': 'Hello',
          },
        ),
      ]);
      await screen.tapText('Rowan');
      final before = screen.app.http.requests.length;
      await screen.tapText('@fern', within: find.byType(ChatUserModal));
      await screen.tapText('Rowan: ', within: find.byType(ChatUserModal));
      await screen.tapText('Ivy: Hello', within: find.byType(ChatUserModal));
      expect(find.byType(ReplyThread), findsNothing);
      expect(find.byType(ChatUserModal), findsOneWidget);
      expect(screen.app.http.requests, hasLength(before));
    });
  });

  testWidgets('replying puts the name in the text field', (tester) async {
    await withChat(tester, (screen) async {
      await screen.receive([chatLine('Good morning')]);
      await screen.type('half a thought');
      await screen.tapText('Rowan');
      await screen.tap(find.byTooltip('Reply'));
      expect(find.byType(ChatUserModal), findsNothing);
      expect(screen.typed, '@rowan ');
    });
  });

  runWidgetCase(
    'chat-screen/known-bugs',
    'the keyboard stays away when replying from the sheet about a person',
    (tester, c) async {
      await withChat(tester, (screen) async {
        await screen.receive([chatLine('Good morning')]);
        await screen.tapText('Rowan');
        await screen.tap(find.byTooltip('Reply'));
        expect(screen.typed, '@rowan ');
        expect(screen.isTyping, isFalse);
      });
    },
  );

  testWidgets('signed out, a person can only be reported', (tester) async {
    await withChat(tester, signedIn: false, (screen) async {
      await screen.receive([chatLine('Good morning')]);
      await screen.tapText('Rowan');
      expect(find.byTooltip('Reply'), findsNothing);
      await screen.tap(find.byTooltip('More').hitTestable());
      expect(find.text('Report Rowan'), findsOneWidget);
      expect(find.text('Block Rowan'), findsNothing);
      expect(find.text('Pin Rowan'), findsNothing);
    });
  });
}

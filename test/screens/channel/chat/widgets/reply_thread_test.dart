import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_user_modal.dart';
import 'package:frosty/screens/channel/chat/widgets/reply_thread.dart';

import '../chat_screen.dart';

String _replyTo(
  String text, {
  required String from,
  required String id,
  String parent = 'message-1',
  String parentText = 'Who has seeds?',
}) => chatLine(
  '@Rowan $text',
  from: from,
  id: id,
  tags: {
    'reply-parent-msg-id': parent,
    'reply-parent-display-name': 'Rowan',
    'reply-parent-user-login': 'rowan',
    'reply-parent-msg-body': parentText.replaceAll(' ', r'\s'),
  },
);

List<String> _thread() => linesIn(find.byType(ReplyThread));

/// Opens the thread from the reply that says [text].
Future<void> _open(ChatScreen screen, String text) =>
    screen.tapText('Rowan: Who has seeds?', within: screen.message(text));

void main() {
  testWidgets('a thread shows the first message and only its replies', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await screen.receive([
        chatLine('Who has seeds? leafHug', tags: {'emotes': 'leafHug:15-21'}),
        _replyTo('I do', from: 'Fern', id: 'message-2'),
        chatLine('unrelated', from: 'Ivy', id: 'message-3'),
        _replyTo(
          'another thread',
          from: 'Ivy',
          id: 'message-4',
          parent: 'message-0',
          parentText: 'Good morning',
        ),
        _replyTo('me too', from: 'Ivy', id: 'message-5'),
      ]);
      await _open(screen, 'I do');
      expect(_thread(), [
        'REPLIES',
        'Rowan: Who has seeds? [leafHug]',
        'Fern: I do',
        'Ivy: me too',
      ]);

      await screen.receive([
        _replyTo('same here', from: 'Oak', id: 'message-6'),
      ]);
      expect(_thread().last, 'Oak: same here');
    });
  });

  testWidgets('a first message the app never saw is quoted', (tester) async {
    await withChat(tester, (screen) async {
      await screen.receive([_replyTo('I do', from: 'Fern', id: 'message-2')]);
      await _open(screen, 'I do');
      expect(_thread(), ['REPLIES', 'Rowan: Who has seeds?', 'Fern: I do']);
    });
  });

  testWidgets('names in the replies of a thread open nothing', (tester) async {
    await withChat(tester, (screen) async {
      screen.knows(userJson(id: '1003', name: 'Ivy'));
      await screen.receive([
        chatLine('Who has seeds?'),
        _replyTo('ask @Ivy', from: 'Fern', id: 'message-2'),
      ]);
      await _open(screen, 'ask');
      final before = screen.app.http.requests.length;
      final reply = find.descendant(
        of: find.byType(ReplyThread),
        matching: find.textContaining('ask @Ivy', findRichText: true),
      );
      await screen.tapText('Fern', within: reply);
      expect(find.byType(ChatUserModal), findsNothing);
      await screen.tapText('@Ivy', within: reply);
      expect(find.byType(ChatUserModal), findsNothing);
      expect(screen.app.http.requests, hasLength(before));
    });
  });

  testWidgets('a reply in a thread can be answered', (tester) async {
    await withChat(tester, (screen) async {
      await screen.receive([
        userState(),
        chatLine('Who has seeds?'),
        _replyTo('I do', from: 'Fern', id: 'message-2'),
      ]);
      await _open(screen, 'I do');
      await screen.longPress(
        find.descendant(
          of: find.byType(ReplyThread),
          matching: find.textContaining('I do', findRichText: true),
        ),
      );
      await screen.tap(find.text('Reply to message'));
      await screen.tapAway();
      expect(find.byType(ReplyThread), findsNothing);

      await screen.type('can I have some?');
      await screen.tap(find.byTooltip('Send'));
      await tester.pumpUntilCaughtUp(screen.server);
      expect(
        screen.server.received,
        contains(
          '@reply-parent-msg-id=message-2 '
          'PRIVMSG #mapletree :can I have some?',
        ),
      );
    });
  });
}

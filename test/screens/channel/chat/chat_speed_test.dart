import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_message.dart';

import 'chat_screen.dart';

const _count = 60;

/// Enough short messages to fill the screen and what is kept ready above it.
List<String> _lines(int count) => [
  for (var i = 0; i < count; i++) _line('leaf number $i'),
];

/// Sent just now, so that merged chats show it last.
String _line(String text) => chatLine(
  text,
  id: text.replaceAll(' ', '-'),
  tags: {'tmi-sent-ts': '${DateTime.now().millisecondsSinceEpoch}'},
);

/// How many texts of messages are built while [body] runs.
Future<int> _drawnDuring(Future<void> Function() body) async {
  var drawn = 0;
  debugOnRebuildDirtyWidget = (element, _) {
    if (element.widget is Text &&
        element.findAncestorWidgetOfExactType<ChatMessage>() != null) {
      drawn++;
    }
  };
  try {
    await body();
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return drawn;
}

void main() {
  testWidgets('a new message leaves the ones on screen alone', (tester) async {
    await withChat(tester, (screen) async {
      await screen.receive(_lines(_count));
      expect(find.byType(ChatMessage).evaluate().length, greaterThan(20));

      final drawn = await _drawnDuring(
        () => screen.receive([_line('one more')]),
      );

      expect(linesIn(screen.messageFinders.last), ['Rowan: one more']);
      expect(drawn, 1);
    });
  });

  testWidgets('merged chats leave the messages on screen alone', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await screen.addChat();
      await screen.toggleOption('Merge chats');
      await screen.receive(_lines(_count));

      final drawn = await _drawnDuring(
        () => screen.receive([_line('one more')]),
      );

      expect(linesIn(screen.messageFinders.last).last, contains('one more'));
      expect(drawn, 1);
    });
  });

  testWidgets('a waiting message draws nothing while chat is followed', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await screen.receive(_lines(5));

      final built = <Widget>[];
      debugOnRebuildDirtyWidget = (element, _) => built.add(element.widget);
      try {
        screen.server.send('${_line('one more')}\r\n');
        await tester.pumpUntil(
          () => screen.chat.messageBuffer.isNotEmpty,
          waitingFor: 'the message to wait',
        );
      } finally {
        debugOnRebuildDirtyWidget = null;
      }

      expect(built, isEmpty);
    });
  });
}

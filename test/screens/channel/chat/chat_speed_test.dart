import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/main.dart' show navigatorKey;
import 'package:frosty/screens/channel/chat/chat.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_message.dart';
import 'package:material_ui/material_ui.dart';

import 'chat_screen.dart';

typedef _Step = Future<void> Function(ChatScreen screen);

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

  testWidgets('merged chats draw nothing while nobody talks', (tester) async {
    await withChat(tester, (screen) async {
      await screen.addChat();
      await screen.toggleOption('Merge chats');
      await screen.receive(_lines(_count));

      final built = <Widget>[];
      debugOnRebuildDirtyWidget = (element, _) => built.add(element.widget);
      try {
        for (var i = 0; i < 25; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      expect(built, isEmpty);

      // Off and on again starts from what every chat has by now.
      await screen.toggleOption('Merge chats');
      await screen.receive([_line('one more')]);
      await screen.toggleOption('Merge chats');
      expect(linesIn(screen.messageFinders.last).last, contains('one more'));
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

  group('a chat nobody can see draws no messages', () {
    for (final (where, hide, show) in <(String, _Step, _Step)>[
      (
        'in another tab',
        (screen) => screen.addChat(),
        (screen) => screen.tap(find.text('MapleTree')),
      ),
      (
        'below another page',
        (screen) async {
          navigatorKey.currentState!
              .push(MaterialPageRoute<void>(builder: (_) => const Scaffold()))
              .ignore();
          await screen.settle();
        },
        (screen) async {
          navigatorKey.currentState!.pop();
          await screen.settle();
        },
      ),
    ]) {
      testWidgets(where, (tester) async {
        await withChat(tester, (screen) async {
          await screen.receive(_lines(_count));
          await hide(screen);

          final drawn = await _drawnDuring(
            () => screen.receive([_line('one more')]),
          );
          expect(drawn, 0);
          // Off, animated emotes stop on their picture too.
          final hidden = find.byType(ChatMessage, skipOffstage: false).first;
          expect(TickerMode.valuesOf(tester.element(hidden)).enabled, isFalse);

          await show(screen);
          expect(linesIn(screen.messageFinders.last), ['Rowan: one more']);
        });
      });
    }

    testWidgets('and it stays where it was read', (tester) async {
      await withChat(tester, (screen) async {
        await screen.receive(_lines(_count));
        await tester.drag(find.byType(Chat), const Offset(0, 300));
        await screen.settle();
        final before = screen.messages.last;

        await screen.addChat();
        await screen.receive([_line('one more')]);
        await screen.tap(find.text('MapleTree'));

        expect(screen.messages.last, before);
        expect(find.text('1 new message'), findsOneWidget);
      });
    });
  });
}

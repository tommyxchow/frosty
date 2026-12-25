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
String _line(String text, {Json tags = const {}}) => chatLine(
  text,
  id: text.replaceAll(' ', '-'),
  tags: {'tmi-sent-ts': '${DateTime.now().millisecondsSinceEpoch}', ...tags},
);

/// A moderator deletes the message with [id].
String _deleted(String id) =>
    '@login=rowan;room-id=2002;target-msg-id=$id '
    ':tmi.twitch.tv CLEARMSG #mapletree :x';

/// A moderator times Rowan out for [seconds], or bans them without any.
String _removed(int? seconds) =>
    '@${seconds == null ? '' : 'ban-duration=$seconds;'}'
    'room-id=2002;target-user-id=1 '
    ':tmi.twitch.tv CLEARCHAT #mapletree :rowan';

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

  for (final merged in [false, true]) {
    group(merged ? 'in merged chats' : 'in one chat', () {
      Future<void> withMessage(
        WidgetTester tester,
        Future<void> Function(ChatScreen screen) body, {
        int before = 0,
      }) => withChat(tester, (screen) async {
        if (merged) {
          await screen.addChat();
          await screen.toggleOption('Merge chats');
        }
        await screen.receive([
          ..._lines(before),
          _line('first one', tags: {'first-msg': '1'}),
          _line('bad words'),
        ]);
        await body(screen);
      });

      testWidgets('a message on screen shows what moderators do to it', (
        tester,
      ) async {
        await withMessage(tester, (screen) async {
          await screen.receive([_deleted('bad-words')]);
          expect('${screen.messages.last}', contains('<message deleted>'));
          await screen.tapText('<message deleted>');
          expect('${screen.messages.last}', contains('bad words'));

          for (final (seconds, says) in [
            (10, 'Timed out for 10 seconds'),
            (600, 'Timed out for 600 seconds'),
            (null, 'Permanently banned'),
          ]) {
            await screen.receive([_removed(seconds)]);
            expect('${screen.messages.last}', contains(says));
          }
        });
      });

      testWidgets('a message is deleted while someone reads back', (
        tester,
      ) async {
        await withMessage(tester, before: _count, (screen) async {
          await tester.drag(find.byType(Chat), const Offset(0, 100));
          await screen.settle();
          expect(screen.message('leaf number 50'), findsOneWidget);
          await screen.receive([_deleted('leaf-number-50')]);
          expect('${screen.messages}', isNot(contains('leaf number 50')));
        });
      });

      testWidgets('a new badge size changes the icon above a message at once', (
        tester,
      ) async {
        await withMessage(tester, (screen) async {
          double size() => tester
              .widget<Icon>(
                find.descendant(
                  of: screen.message('first one'),
                  matching: find.byIcon(Icons.auto_awesome_rounded),
                ),
              )
              .size!;
          final before = size();
          screen.app.settings.badgeScale *= 2;
          await screen.settle();
          expect(size(), before * 2);
        });
      });
    });
  }

  testWidgets('merged chats fade the messages of the chats behind the open '
      'one', (tester) async {
    await withChat(tester, settings: {'focusCurrentChannel': true}, (
      screen,
    ) async {
      await screen.addChat();
      await screen.toggleOption('Merge chats');
      await screen.receive([_line('hello')]);
      double fade() =>
          tester
              .widgetList<Opacity>(
                find.descendant(
                  of: screen.message('hello'),
                  matching: find.byType(Opacity),
                ),
              )
              .firstOrNull
              ?.opacity ??
          1;
      expect(fade(), lessThan(1));
      screen.tabs.setActiveTab(0);
      await screen.settle();
      expect(fade(), 1);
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

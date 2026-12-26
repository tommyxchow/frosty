import 'package:flutter_test/flutter_test.dart';

import 'chat_screen.dart';

const _recentUrl =
    'https://recent-messages.robotty.de/api/v2/recent-messages/mapletree';

/// Each a millisecond after the one before, and in 2100, since the app's own
/// lines, like its welcome, are from today.
String _numbered(int i) => chatLine(
  'message $i',
  id: 'numbered-$i',
  tags: {'tmi-sent-ts': '${4102444800000 + i}'},
);

/// Whether the message that says exactly [text] is on screen.
bool _shows(ChatScreen screen, String text) =>
    screen.messages.any((lines) => lines.last.endsWith('Rowan: $text'));

/// Drags the list by [pixels], down to older messages or up to newer ones.
Future<void> _scroll(ChatScreen screen, double pixels) async {
  await screen.tester.drag(screen.messageFinders[3], Offset(0, pixels));
  await screen.settle();
}

/// Lets the app try to connect again and again until [done]. Each try needs the
/// sockets to talk, and the app waits in between.
Future<void> _retryUntil(WidgetTester tester, bool Function() done) async {
  final patience = Stopwatch()..start();
  while (!done()) {
    expect(patience.elapsed, lessThan(const Duration(seconds: 20)));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('messages from before can be loaded first', (tester) async {
    await withChat(
      tester,
      settings: {'showRecentMessages': true},
      answers: (app) => app.http.mock.onGet(
        _recentUrl,
        (server) => server.reply(200, {
          'messages': [chatLine('from before')],
        }),
      ),
      (screen) async {
        expect(screen.messages, [
          ['Connecting to chat...'],
          ['Rowan: from before'],
          ["Welcome to MapleTree's chat"],
        ]);
      },
    );
  });

  testWidgets('chat connects even when messages from before cannot load', (
    tester,
  ) async {
    await withChat(
      tester,
      settings: {'showRecentMessages': true},
      answers: (app) =>
          app.http.mock.onGet(_recentUrl, (server) => server.reply(500, null)),
      (screen) async {
        expect(screen.app.http.requestsTo(_recentUrl), hasLength(1));
        await screen.receive([chatLine('hello')]);
        expect(screen.messages.last, ['Rowan: hello']);
      },
    );
  });

  testWidgets('a chat delay holds messages back until it is turned off', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      screen.app.settings.chatDelay = 30;
      await screen.receive([chatLine('hello')]);
      expect(find.textContaining('hello', findRichText: true), findsNothing);
      screen.app.settings.chatDelay = 0;
      await screen.settle();
      expect(screen.messages.last, ['Rowan: hello']);
    });
  });

  testWidgets('after the last try to reconnect, a link in chat tries again', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      final chat = screen.app.sockets.chat..refusing = true;
      final link = find.textContaining(
        'Chat is disconnected. Frosty will keep trying. Reconnect',
        findRichText: true,
      );
      screen.server.drop();
      await _retryUntil(tester, () => link.evaluate().isNotEmpty);

      chat.refusing = false;
      await screen.tapText('Reconnect');
      screen.server = await screen.joined('mapletree');
      await screen.receive([chatLine('hello')]);
      expect(screen.messages.last, ['Rowan: hello']);
      expect(screen.app.uncaught, isEmpty);
    });
  });

  for (final merged in [false, true]) {
    group(merged ? 'chats shown as one' : 'one chat', () {
      Future<void> withMessages(
        WidgetTester tester,
        Future<void> Function(ChatScreen screen) body, {
        int count = 40,
      }) => withChat(tester, (screen) async {
        if (merged) {
          await screen.addChat();
          await screen.toggleOption('Merge chats');
        }
        await screen.receive([for (var i = 0; i < count; i++) _numbered(i)]);
        await body(screen);
      });

      testWidgets('the newest message is always in view', (tester) async {
        await withMessages(tester, (screen) async {
          expect(_shows(screen, 'message 39'), isTrue);
          expect(_shows(screen, 'message 0'), isFalse);
          await screen.receive([_numbered(40)]);
          expect(_shows(screen, 'message 40'), isTrue);
          expect(find.text('Go to newest'), findsNothing);
        });
      });

      testWidgets('scrolling up holds new messages back until resumed', (
        tester,
      ) async {
        await withMessages(tester, (screen) async {
          await _scroll(screen, 300);
          expect(find.text('Go to newest'), findsOneWidget);
          final before = screen.messages;

          await screen.receive([_numbered(40)]);
          expect(find.text('1 new message'), findsOneWidget);
          await screen.receive([_numbered(41)]);
          expect(find.text('2 new messages'), findsOneWidget);
          expect(screen.messages, before);

          await screen.tap(find.text('2 new messages'));
          expect(_shows(screen, 'message 41'), isTrue);
          expect(find.textContaining('new message'), findsNothing);
          expect(find.text('Go to newest'), findsNothing);
          await screen.receive([_numbered(43)]);
          expect(_shows(screen, 'message 43'), isTrue);
        });
      });

      testWidgets('what is being read stays while lines below it change', (
        tester,
      ) async {
        await withMessages(tester, count: 80, (screen) async {
          await _scroll(screen, 300);
          double bottomOf(int i) =>
              tester.getBottomLeft(screen.message('message $i')).dy;
          final shown = [
            for (final lines in screen.messages)
              int.parse(lines.last.split(' ').last),
          ];
          // The top line may be cut off, and the last ones make room.
          final read = shown[2];
          final newer = shown[4];
          final readAt = bottomOf(read);
          final newerAt = bottomOf(newer);

          // Two in view, and then two that are still below it.
          for (final i in [newer, read + 1, shown.last + 1, 79]) {
            await screen.receive([
              '@login=rowan;target-msg-id=numbered-$i '
                  ':tmi.twitch.tv CLEARMSG #mapletree :message $i',
            ]);
            expect(bottomOf(read), readAt, reason: 'message $i was deleted');
          }
          expect(find.text('Message deleted'), findsWidgets);
          expect(bottomOf(newer + 1), greaterThan(newerAt));

          await screen.tap(find.text('Go to newest'));
          await screen.receive([_numbered(80)]);
          expect(_shows(screen, 'message 80'), isTrue);
        });
      });

      testWidgets('a wall of text deleted below does not go to the newest', (
        tester,
      ) async {
        await withMessages(tester, count: 80, (screen) async {
          await screen.receive([
            chatLine(
              'spam ' * 90,
              id: 'wall',
              tags: {'tmi-sent-ts': '4102444800080'},
            ),
          ]);
          // Further than the bar at the bottom is high, and no further than the
          // wall is.
          await _scroll(screen, 100);
          expect(find.text('Go to newest'), findsOneWidget);
          await screen.receive([
            '@login=rowan;target-msg-id=wall '
                ':tmi.twitch.tv CLEARMSG #mapletree :spam',
          ]);
          expect(find.text('Go to newest'), findsOneWidget);
          await screen.receive([_numbered(81)]);
          expect(find.text('1 new message'), findsOneWidget);
        });
      });

      testWidgets('scrolling back down by hand resumes too', (tester) async {
        await withMessages(tester, (screen) async {
          await _scroll(screen, 300);
          await screen.receive([_numbered(40)]);
          await _scroll(screen, -600);
          expect(find.textContaining('new message'), findsNothing);
          expect(find.text('Go to newest'), findsNothing);
          expect(_shows(screen, 'message 40'), isTrue);
        });
      });

      testWidgets('every earlier message can be scrolled to', (tester) async {
        await withMessages(tester, count: 180, (screen) async {
          for (var i = 0; i < 40 && !_shows(screen, 'message 0'); i++) {
            await _scroll(screen, 500);
          }
          expect(_shows(screen, 'message 0'), isTrue);
        });
      });

      testWidgets('a message stays under the finger that holds it', (
        tester,
      ) async {
        await withMessages(tester, (screen) async {
          final held = screen.message('message 38');
          final before = screen.messages;
          final finger = await tester.startGesture(tester.getCenter(held));
          await tester.pump(const Duration(milliseconds: 100));
          final server = screen.server
            ..send([for (var i = 40; i < 60; i++) _numbered(i)].join('\r\n'))
            ..send('\r\n');
          await tester.pumpUntilCaughtUp(server);
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pump();
          expect(screen.messages, before);

          await tester.pump(const Duration(milliseconds: 100));
          await finger.up();
          await screen.settle();
          expect(
            find.text('Copy message'),
            findsOneWidget,
            reason: 'the hold was long enough',
          );
          await screen.tap(find.text('Copy message'));
          expect(screen.app.phone.system.clipboard, 'message 38');
          expect(_shows(screen, 'message 59'), isTrue);
        });
      });

      testWidgets('new messages wait for a finger to lift', (tester) async {
        await withMessages(tester, (screen) async {
          final newest = find.textContaining('message 40', findRichText: true);
          final finger = await tester.startGesture(
            tester.getCenter(screen.message('message 38')),
          );
          final server = screen.server..send('${_numbered(40)}\r\n');
          await tester.pumpUntilCaughtUp(server);
          // Long enough for a batch, too short to open the menu.
          await tester.pump(const Duration(milliseconds: 250));
          expect(newest, findsNothing);
          await finger.up();
          await screen.settle();
          expect(newest, findsOneWidget);
          expect(find.text('Copy message'), findsNothing);
        });
      });

      testWidgets('a finger that moves holds nothing back', (tester) async {
        await withMessages(tester, (screen) async {
          final finger = await tester.startGesture(
            tester.getCenter(screen.message('message 38')),
          );
          await finger.moveBy(const Offset(40, 0));
          await screen.receive([_numbered(40)]);
          expect(
            find.textContaining('message 40', findRichText: true),
            findsOneWidget,
          );
          await finger.up();
          await screen.settle();
        });
      });
    });
  }
}

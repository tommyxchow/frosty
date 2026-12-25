import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'fake_chat.dart';

const notSent = "Your message wasn't sent. It's still in the text box.";

/// The app calls a message sent after this long, confirmed or not.
const patience = Duration(seconds: 10, milliseconds: 100);

void main() {
  /// What a person sees when their message is lost: their words are still
  /// there, chat doesn't show them, and a notice says so.
  void expectUnsent(FakeChat chat, String text) {
    expect(chat.store.textController.text, text);
    expect(chat.shown, isNot(contains(text)));
    expect(chat.store.notification, notSent);
    expect(chat.store.isWaitingForAck, isFalse);
  }

  void expectSent(FakeChat chat, String text) {
    expect(chat.shown.where((line) => line == text), hasLength(1));
    expect(chat.store.textController.text, isEmpty);
    expect(chat.store.isWaitingForAck, isFalse);
  }

  group('a line that died silently', () {
    testWidgets('keeps the message in the text box and says it was not sent', (
      tester,
    ) async {
      await withChat(tester, (chat) async {
        await chat.join();
        chat.answersPings = false;
        chat.type('Good morning');
        await tester.pump(const Duration(seconds: 9));
        expect(chat.store.isWaitingForAck, isTrue);

        await tester.pump(const Duration(seconds: 1, milliseconds: 100));
        expectUnsent(chat, 'Good morning');
      });
    });

    testWidgets('is not trusted for what it said before the message', (
      tester,
    ) async {
      await withChat(tester, (chat) async {
        await chat.join();
        chat.type('First');
        chat.say(userState(id: 'sent-1'));
        await chat.catchUp();
        expectSent(chat, 'First');

        chat.answersPings = false;
        chat.type('Second');
        await tester.pump(patience);
        expectUnsent(chat, 'Second');
      });
    });

    testWidgets('is not trusted for a late answer to an earlier message', (
      tester,
    ) async {
      await withChat(tester, (chat) async {
        await chat.join();
        chat.answersPings = false;
        chat.type('First');
        chat.say(userState(id: 'sent-1'));
        await chat.catchUp();
        final ping = chat.lines.last.lastWhere((it) => it.startsWith('PING'));

        chat.type('Second');
        chat.say(':tmi.twitch.tv PONG tmi.twitch.tv ${ping.substring(5)}');
        await chat.catchUp();
        await tester.pump(patience);
        expectUnsent(chat, 'Second');
      });
    });

    testWidgets('is replaced, so sending again works and sends it once', (
      tester,
    ) async {
      await withChat(tester, (chat) async {
        await chat.join();
        chat.answersPings = false;
        chat.type('Good morning');
        await tester.pump(patience);
        chat.answersPings = true;
        await chat.welcomeLine(2);
        // Coming back must not send it by itself or call it sent.
        await tester.pump(patience);
        expect(
          chat.lines[1].where((line) => line.contains('PRIVMSG')),
          isEmpty,
        );
        expect(chat.shown, isNot(contains('Good morning')));

        chat.type(chat.store.textController.text);
        chat.say(userState(id: 'sent-1'));
        await chat.catchUp();
        expectSent(chat, 'Good morning');
        expect(chat.lines[1].where((line) => line.contains('PRIVMSG')), [
          'PRIVMSG #mapletree :Good morning',
        ]);
      });
    });
  });

  testWidgets('sending again before the new line is up sends nothing', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      await chat.join();
      chat.answersPings = false;
      final stalled = chat.stalled = Completer<void>();
      chat.type('Good morning');
      await tester.pump(patience);
      await chat.until(() => chat.tries == 2, 'the app to reconnect');
      chat.type(chat.store.textController.text);

      stalled.complete();
      await chat.welcomeLine(2);
      expect(chat.messagesReceived, ['PRIVMSG #mapletree :Good morning']);
      expect(chat.store.textController.text, 'Good morning');
      expect(chat.store.isConnected, isTrue);
    });
  });

  testWidgets('a message pasted while another is sending goes behind it', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      await chat.join();
      chat.answersPings = false;
      chat.type('Good morning');
      chat.store.replaceInput('How are you?');
      expect(chat.store.textController.text, 'Good morning How are you?');

      await tester.pump(patience);
      expect(chat.store.isWaitingForAck, isFalse);
      expect(chat.store.textController.text, 'Good morning How are you?');
    });
  });

  testWidgets('a message pasted while another is sending stays once that is '
      'sent', (tester) async {
    await withChat(tester, (chat) async {
      await chat.join();
      chat.type('Good morning');
      chat.store.replaceInput('How are you?');
      await chat.catchUp();
      await tester.pump(const Duration(seconds: 11));
      expect(chat.store.isWaitingForAck, isFalse);
      expect(chat.store.textController.text.trim(), 'How are you?');
    });
  });

  group('a live line', () {
    testWidgets(
      'still counts an unconfirmed message as sent after 10 seconds',
      (tester) async {
        await withChat(tester, (chat) async {
          await chat.join();
          chat.type('Good morning');
          await chat.catchUp();
          await tester.pump(const Duration(seconds: 9));
          expect(chat.store.isWaitingForAck, isTrue);

          await tester.pump(const Duration(seconds: 1, milliseconds: 100));
          expectSent(chat, 'Good morning');
          expect(chat.store.notification, isNull);
          expect(chat.tries, 1);
        });
      },
    );

    testWidgets('that drops after answering leaves the message as sent', (
      tester,
    ) async {
      await withChat(tester, (chat) async {
        await chat.join();
        chat.type('Good morning');
        await chat.catchUp();
        await chat.drop();
        expectSent(chat, 'Good morning');
      });
    });
  });

  testWidgets('tapping Reconnect while sending says it was not sent', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      await chat.join();
      chat.answersPings = false;
      chat.type('Good morning');
      chat.store.connectToChat();
      expectUnsent(chat, 'Good morning');

      // Joining gets the same kind of line that confirms a message.
      await chat.welcomeLine(2);
      await tester.pump(patience);
      expect(chat.shown, isNot(contains('Good morning')));
      expect(chat.store.textController.text, 'Good morning');
      expect(chat.messagesReceived, ['PRIVMSG #mapletree :Good morning']);
    });
  });

  testWidgets('losing the line while sending says it was not sent', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      await chat.join();
      chat.answersPings = false;
      chat.type('Good morning');
      await chat.drop();
      expectUnsent(chat, 'Good morning');
    });
  });

  testWidgets('joining does not confirm a message already on its way', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      chat.store;
      for (final (line, text) in ['Good morning', 'Good evening'].indexed) {
        await chat.until(
          () => chat.lines.length > line && chat.lines.last.length == 4,
          'the app to join',
        );
        chat.say(welcome);
        await chat.catchUp();
        chat.type(text);
        chat.say(userState());
        await chat.catchUp();
        expect(chat.store.isWaitingForAck, isTrue);

        chat.say(userState(id: 'sent-$line'));
        await chat.catchUp();
        expectSent(chat, text);
        chat.store.connectToChat();
      }
    });
  });

  group('a message Twitch refuses', () {
    Future<void> refuse(
      WidgetTester tester,
      String notice, {
      Map<String, dynamic> settings = const {},
    }) => withChat(tester, settings: settings, (chat) async {
      await chat.join();
      chat.type('Good morning');
      chat.say(notice);
      await chat.catchUp();
      await tester.pump(patience);
      expect(chat.store.textController.text, 'Good morning');
      expect(chat.shown, isNot(contains('Good morning')));
    });

    testWidgets('stays in the text box when a muted word hides the reason', (
      tester,
    ) async {
      await refuse(
        tester,
        '@msg-id=msg_slowmode :tmi.twitch.tv NOTICE #mapletree '
        ':You are sending messages too quickly.',
        settings: {
          'mutedWords': ['quickly'],
          'matchWholeWord': false,
        },
      );
    });

    testWidgets('stays in the text box when it is an unknown command', (
      tester,
    ) async {
      await refuse(
        tester,
        '@msg-id=unrecognized_cmd :tmi.twitch.tv NOTICE #mapletree '
        ':Unrecognized command: /wave',
      );
    });
  });
}

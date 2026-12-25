import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'fake_chat.dart';

const disconnected = 'Chat disconnected. Please check your connection.';
const refused = 'Twitch refused your login. Please log in again.';

void main() {
  /// Long enough for the five quick tries to fail.
  const quickTries = Duration(seconds: 16);

  /// How long someone waits at most after that, once the network is back.
  const slowWait = Duration(seconds: 30);

  testWidgets('chat comes back by itself after a long time offline', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      await chat.join();
      await chat.goOffline();
      await chat.wait(quickTries);
      expect(chat.shown.last, disconnected);

      final reports = crashReports;
      await chat.wait(const Duration(minutes: 3));
      expect(crashReports, reports);
      // One notice, however many tries.
      expect(chat.shown.where((line) => line == disconnected), hasLength(1));
      // The first line, five quick tries, and one every 30 seconds.
      expect(chat.tries, 6 + 6);

      chat.refusing = false;
      await chat.welcomeLine(2, within: slowWait);
      expect(chat.store.isConnected, isTrue);
      expect(chat.shown, isNot(contains(disconnected)));
      expect(chat.shown, contains(startsWith('Reconnected (')));
    });
  });

  testWidgets('a try that never gets an answer makes way for the next', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      await chat.join();
      final stalled = chat.stalled = Completer<void>();
      await chat.drop();
      await chat.wait(const Duration(minutes: 3));
      expect(chat.shown.last, disconnected);
      final before = chat.tries;
      await chat.wait(const Duration(minutes: 1));
      expect(chat.tries, greaterThan(before));

      chat.stalled = null;
      await chat.welcomeLine(2, within: const Duration(seconds: 45));
      expect(chat.store.isConnected, isTrue);

      // The tries that were given up on don't linger if they open after all.
      stalled.complete();
      await chat.until(() => chat.lines.length == chat.tries, 'the late ones');
      await chat.until(() => chat.open == 1, 'the late ones to close');
      expect(chat.store.isConnected, isTrue);
    });
  });

  testWidgets('a line that opens but is never welcomed makes way too', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      await chat.join();
      await chat.drop();
      await chat.until(() => chat.lines.length == 2, 'the app to try again');
      await chat.welcomeLine(3, within: const Duration(seconds: 16));
      expect(chat.store.isConnected, isTrue);
    });
  });

  testWidgets('chat waits for an account after logging out failed offline', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      await chat.join();
      await chat.goOffline();
      // The account is cleared before the part that needs the network.
      final willow = chat.details;
      chat.details = null;
      await chat.wait(const Duration(minutes: 1));

      chat.details = willow;
      chat.refusing = false;
      await chat.welcomeLine(2, within: slowWait);
      expect(chat.lines.last, contains('NICK willow'));
    });
  });

  testWidgets('coming back to a line that died silently replaces it', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      await chat.join();
      chat.answersPings = false;
      await chat.leaveAppAndReturn();
      await chat.welcomeLine(2, within: const Duration(seconds: 5));
      expect(chat.store.isConnected, isTrue);
    });
  });

  testWidgets('coming back while a message is unconfirmed checks the line', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      await chat.join();
      chat.type('Good morning');
      await chat.catchUp();
      chat.answersPings = false;
      await chat.leaveAppAndReturn();
      await chat.welcomeLine(2, within: const Duration(seconds: 5));
      expect(chat.store.isConnected, isTrue);
    });
  });

  testWidgets('coming back gives a message on its way its full time', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      await chat.join();
      chat.answersPings = false;
      await chat.leaveAppAndReturn();
      await chat.wait(const Duration(seconds: 3));
      chat.type('Good morning');
      await chat.wait(const Duration(seconds: 3));
      expect(chat.store.isWaitingForAck, isTrue);

      chat.say(userState(id: 'sent-1'));
      await chat.catchUp();
      expect(chat.shown.last, 'Good morning');
      expect(chat.tries, 1);
    });
  });

  testWidgets('coming back during a slow try makes the next one quick', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      await chat.join();
      await chat.goOffline();
      await chat.wait(quickTries);
      chat.refusing = false;
      chat.stalled = Completer<void>();
      final before = chat.tries;
      await chat.wait(slowWait);
      expect(chat.tries, before + 1);

      await chat.leaveAppAndReturn();
      chat.stalled = null;
      await chat.welcomeLine(2, within: const Duration(seconds: 17));
      expect(chat.store.isConnected, isTrue);
    });
  });

  testWidgets('coming back during a try leaves it alone', (tester) async {
    await withChat(tester, (chat) async {
      await chat.join();
      final stalled = chat.stalled = Completer<void>();
      await chat.drop();
      await chat.until(() => chat.tries == 2, 'the app to try again');
      await chat.leaveAppAndReturn();
      stalled.complete();
      await chat.welcomeLine(2);
      expect(chat.tries, 2);
    });
  });

  testWidgets('chat tries at once when the app comes back', (tester) async {
    await withChat(tester, (chat) async {
      await chat.join();
      await chat.goOffline();
      await chat.wait(quickTries);

      chat.refusing = false;
      await chat.leaveAppAndReturn();
      await chat.welcomeLine(2);
      expect(chat.store.isConnected, isTrue);

      // The wait it cut short must not open another line.
      await chat.wait(slowWait);
      expect(chat.lines, hasLength(2));
      expect(chat.store.isConnected, isTrue);
    });
  });

  testWidgets('coming back to the app gives the quick tries another go', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      await chat.join();
      await chat.goOffline();
      await chat.wait(quickTries);
      final before = chat.tries;
      await chat.leaveAppAndReturn();
      await chat.wait(quickTries);
      expect(chat.tries, before + 5);
      expect(chat.shown.where((line) => line == disconnected), hasLength(1));
    });
  });

  testWidgets('coming back to the app leaves a working chat alone', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      await chat.join();
      await chat.leaveAppAndReturn();
      await chat.catchUp();
      await chat.wait(slowWait);
      expect(chat.tries, 1);
    });
  });

  testWidgets('tapping Reconnect during the long wait tries at once', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      await chat.join();
      await chat.goOffline();
      await chat.wait(quickTries);
      chat.refusing = false;
      chat.store.messages
          .lastWhere((message) => message.actionLabel == 'Reconnect')
          .actionCallback!();
      await chat.welcomeLine(2);
      expect(chat.store.isConnected, isTrue);
      expect(chat.shown, isNot(contains(disconnected)));
      await chat.wait(slowWait);
      expect(chat.lines, hasLength(2));
    });
  });

  testWidgets('choosing Reconnect in the menu during a wait keeps its line', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      await chat.join();
      await chat.goOffline();
      chat.refusing = false;
      chat.store.connectToChat();
      await chat.welcomeLine(2);
      await chat.wait(slowWait);
      expect(chat.lines, hasLength(2));
      expect(chat.store.isConnected, isTrue);
    });
  });

  testWidgets('leaving the channel stops the tries', (tester) async {
    await withChat(tester, (chat) async {
      await chat.join();
      await chat.goOffline();
      await chat.wait(quickTries);
      final before = chat.tries;
      chat.leave();
      await chat.leaveAppAndReturn();
      await chat.wait(const Duration(minutes: 2));
      expect(chat.tries, before);
    });
  });

  testWidgets('leaving before recent messages load never joins', (
    tester,
  ) async {
    await withChat(tester, settings: {'showRecentMessages': true}, (
      chat,
    ) async {
      final loading = chat.offline.hold = Completer<void>();
      chat.store;
      await chat.wait(const Duration(seconds: 2));
      chat.leave();
      loading.complete();
      await chat.wait(slowWait);
      expect(chat.tries, 0);
    });
  });

  group('a login that Twitch refuses', () {
    Future<void> refuse(
      FakeChat chat, [
      String reason = 'Login authentication failed',
    ]) async {
      await chat.join();
      await chat.drop();
      await chat.until(
        () => chat.lines.length == 2 && chat.lines.last.length == 4,
        'the app to join again',
      );
      chat.say(':tmi.twitch.tv NOTICE * :$reason');
      await chat.until(() => chat.shown.contains(refused), 'the notice');
    }

    for (final reason in [
      'Login authentication failed',
      'Improperly formatted auth',
    ]) {
      testWidgets('is said once and not tried again: $reason', (tester) async {
        await withChat(tester, (chat) async {
          await refuse(chat, reason);
          await chat.leaveAppAndReturn();
          await chat.wait(const Duration(minutes: 2));
          expect(chat.tries, 2);
          expect(chat.shown.where((line) => line == refused), hasLength(1));
        });
      });
    }

    testWidgets('is over once you log in again', (tester) async {
      await withChat(tester, (chat) async {
        await refuse(chat);
        chat.logOut();
        await chat.welcomeLine(3);
        expect(chat.store.isConnected, isTrue);
        expect(chat.shown, isNot(contains(refused)));

        // The next lost line is tried again like any other.
        await chat.drop();
        await chat.welcomeLine(4);
        expect(chat.store.isConnected, isTrue);
      });
    });
  });

  testWidgets('emotes and badges are asked for again only once chat is back', (
    tester,
  ) async {
    await withChat(tester, (chat) async {
      List<Uri> asked() => chat.offline.asked;
      await chat.join();
      final once = asked().length;
      await chat.goOffline();
      await chat.wait(const Duration(minutes: 2));
      expect(asked(), hasLength(once));

      chat.refusing = false;
      await chat.welcomeLine(2, within: slowWait);
      expect(
        asked().where((uri) => uri.host == '7tv.io' && '$uri'.contains('2002')),
        hasLength(2),
      );
    });
  });

  testWidgets('live emote changes start once chat is back', (tester) async {
    await withChat(tester, (chat) async {
      await chat.join();
      expect(chat.sevenTVTries, 0);
      final loading = chat.offline.hold = Completer<void>();
      await chat.drop();
      await chat.welcomeLine(2);
      // Opened offline, the channel's emote set is only known by now.
      chat.offline.answers['https://7tv.io/v3/users/twitch/2002'] =
          '{"emote_set": {"id": "emote-set", "emotes": []}}';
      loading.complete();
      await chat.until(() => chat.sevenTVTries == 1, 'the 7TV line');
    });
  });
}

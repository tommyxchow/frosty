import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../../../support/records.dart';
import '../../../support/test_app.dart';

void main() {
  testWidgets('chat joins the channel, then shows a message', (tester) async {
    await withApp(tester, (app) async {
      await app.signIn();
      final chat = app.openChat();
      List<String?> shown() => [
        for (final message in chat.messages) message.message,
      ];
      expect(shown(), ['Connecting to chat...']);

      final server = app.sockets.chat;
      await tester.pumpUntil(
        () => server.received.length == 4,
        waitingFor: 'the app to join',
      );
      expect(server.received, [
        'CAP REQ :twitch.tv/tags twitch.tv/commands',
        'PASS oauth:FAKE-TOKEN',
        'NICK willow',
        'JOIN #mapletree',
      ]);

      server.send(':tmi.twitch.tv 001 willow :Welcome, GLHF!\r\n');
      server.send('${chatLine('Good morning')}\r\n');
      await tester.pumpUntilCaughtUp(server.latest);
      expect(shown(), isNot(contains('Good morning')));

      // Messages arrive in batches, five times a second.
      await tester.pump(const Duration(milliseconds: 200));
      expect(shown().last, 'Good morning');
    });
  });

  testWidgets('chat asks 7TV for live changes to the channel emotes', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final chat = app.openChat();
      await tester.pumpUntil(
        () =>
            app.sockets.chat.connections.isNotEmpty &&
            chat.assetsStore.sevenTvEmoteSetId != null,
        waitingFor: 'chat and its emotes',
      );
      app.sockets.chat.send(':tmi.twitch.tv 001 rowan :Welcome, GLHF!\r\n');

      final server = app.sockets.events;
      await tester.pumpUntil(
        () => server.received.isNotEmpty,
        waitingFor: 'the app to ask for changes',
      );
      expect(jsonDecode(server.received.single), {
        'op': 35,
        'd': {
          'type': 'emote_set.update',
          'condition': {'object_id': 'emote-set-1'},
        },
      });
    });
  });

  testWidgets('chat keeps trying when Twitch turns it away', (tester) async {
    await withApp(tester, (app) async {
      final server = app.sockets.chat..refusing = true;
      app.openChat();
      // The first try, and a second one straight after.
      await tester.pumpUntil(
        () => server.attempts == 2,
        waitingFor: 'a second try',
      );

      server.refusing = false;
      await tester.pumpUntil(
        () => app.uncaught.length == 2,
        waitingFor: 'both refusals',
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpUntil(
        () => server.received.contains('JOIN #mapletree'),
        waitingFor: 'the app to join',
      );
      expect(server.received, contains('PASS oauth:FAKE-GUEST-TOKEN'));
    });
  });

  testWidgets('chat stays connected for an hour', (tester) async {
    await withApp(tester, (app) async {
      final chat = app.openChat();
      final server = app.sockets.chat;
      await tester.pumpUntil(
        () => server.received.contains('JOIN #mapletree'),
        waitingFor: 'the app to join',
      );
      server.send(':tmi.twitch.tv 001 rowan :Welcome, GLHF!\r\n');
      await app.passTime(const Duration(hours: 1));
      expect(chat.isConnected, isTrue);
      expect(server.attempts, 1);
    });
  });
}

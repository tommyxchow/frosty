import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_app.dart';
import 'chat_script.dart';

void main() {
  runChatCases('chat/connecting', joined: false);
  runChatCases('chat/reconnecting');
  runChatCases('chat/coming_back');
  runChatCases('chat/leaving');
  runChatCases('chat/opening');
  runChatCases('chat/crash_reports');
  runChatCases('chat/joined_before', joined: false);
  runChatCases('chat/leaving_early', joined: false);

  testWidgets('chat keeps trying when Twitch turns it away', (tester) async {
    await withApp(tester, (app) async {
      final server = app.sockets.chat..refusing = true;
      app.openChat();
      // The first try, and a second one straight after.
      await tester.pumpUntil(
        () => server.attempts == 2,
        waitingFor: 'a second try',
      );

      await tester.pumpUntil(
        () => app.phone.firebase.errors.length == 2,
        waitingFor: 'both refusals',
      );
      server.refusing = false;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpUntil(
        () => server.received.contains('JOIN #mapletree'),
        waitingFor: 'the app to join',
      );
      expect(server.received, contains('PASS oauth:FAKE-GUEST-TOKEN'));
      // The phone would report each of these a second time, as an error that
      // nothing handled.
      expect(app.uncaught, isEmpty);
    });
  });

  testWidgets('a 7TV line that is turned away is reported once', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      app.sockets.events.refusing = true;
      app.openChat();
      final server = app.sockets.chat;
      await tester.pumpUntil(
        () => server.received.contains('JOIN #mapletree'),
        waitingFor: 'the app to join',
      );
      server.send(':tmi.twitch.tv 001 rowan :Welcome, GLHF!\r\n');
      await tester.pumpUntil(
        () => app.phone.firebase.errors.isNotEmpty,
        waitingFor: 'the report',
      );
      await tester.pumpUntilCaughtUp(server.latest);
      expect(app.phone.firebase.errors, hasLength(1));
      expect(app.uncaught, isEmpty);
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
      await tester.pumpUntil(() => chat.isConnected, waitingFor: 'the welcome');
      await app.passTime(const Duration(hours: 1));
      expect(chat.isConnected, isTrue);
      expect(server.attempts, 1);
    });
  });
}

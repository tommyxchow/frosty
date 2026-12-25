import 'package:flutter_test/flutter_test.dart';

import '../../../support/records.dart';
import '../../../support/test_app.dart';

void main() {
  testWidgets('signing in again brings back a chat that refused the old '
      'sign-in', (tester) async {
    await withApp(tester, (app) async {
      await app.signIn();
      app.openChat();
      await app.joins(1);
      app.sockets.chat.send(
        ':tmi.twitch.tv NOTICE * :Login authentication failed\r\n',
      );
      await tester.pumpUntil(
        () => !app.sockets.chat.latest.isOpen,
        waitingFor: 'the app to give up on the old sign-in',
      );
      await tester.pump(const Duration(minutes: 2));
      expect(app.sockets.chat.attempts, 1);

      await app.signIn();
      await app.joins(2);
      expect(app.names, ['NICK willow', 'NICK willow']);
    });
  });

  testWidgets('signing in as someone else goes on in chat as them', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await app.signIn();
      final chat = app.openChat();
      await app.joins(1);
      app.sockets.chat.send(':tmi.twitch.tv 001 willow :Welcome, GLHF!\r\n');
      await tester.pumpUntilCaughtUp(app.sockets.chat.latest);
      expect(chat.isConnected, isTrue);

      await app.signIn(user: userJson(id: '9002', name: 'Hazel'));
      await app.joins(2);
      expect(app.names, ['NICK willow', 'NICK hazel']);
    });
  });

  testWidgets('signing in again counts when only the profile fails to load', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await app.signIn();
      app.openChat();
      await app.joins(1);

      app.http.mock.onGet(
        'https://api.twitch.tv/helix/users',
        (server) => server.reply(503, null),
      );
      await tester.pumpThrough(app.auth.login(token: 'FAKE-NEW-TOKEN'));
      expect(app.auth.isLoggedIn, isTrue);
      await app.joins(2);
      expect(
        app.sockets.chat.received.where((line) => line.startsWith('PASS ')),
        ['PASS oauth:FAKE-TOKEN', 'PASS oauth:FAKE-NEW-TOKEN'],
      );
    });
  });
}

extension on TestApp {
  /// The names the app gave chat, one for each connection.
  List<String> get names => [
    for (final line in sockets.chat.received)
      if (line.startsWith('NICK ')) line,
  ];

  /// Waits until the app joined a channel [times] times.
  Future<void> joins(int times) => tester.pumpUntil(
    () =>
        sockets.chat.received
            .where((line) => line.startsWith('JOIN '))
            .length ==
        times,
    waitingFor: 'chat to be joined $times times',
  );
}

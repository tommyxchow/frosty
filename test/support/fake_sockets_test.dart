import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'fake_sockets.dart';

const chatAddress = 'wss://irc-ws.chat.twitch.tv:443';
const eventsAddress = 'wss://events.7tv.io/v3';

/// Connects the way the app does.
Future<WebSocket> connect(String address) =>
    WebSocket.connect(address, customClient: HttpClient());

void main() {
  test('each address reaches its own server, both ways', () async {
    final sockets = await FakeSockets.start();
    final chat = await connect(chatAddress);
    final events = await connect(eventsAddress);

    chat.add('hello from the app');
    while (sockets.chat.received.isEmpty) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(sockets.chat.received, ['hello from the app']);
    expect(sockets.events.received, isEmpty);

    sockets.chat.send('hello from chat');
    sockets.events.send('hello from events');
    expect(await chat.first, 'hello from chat');
    expect(await events.first, 'hello from events');
  });

  test('a server can close properly or drop the line', () async {
    final sockets = await FakeSockets.start();
    final closed = await connect(chatAddress);
    sockets.chat.latest.close(WebSocketStatus.goingAway);
    await closed.drain<void>();
    expect(closed.closeCode, WebSocketStatus.goingAway);

    final dropped = await connect(chatAddress);
    sockets.chat.latest.drop();
    await dropped.drain<void>();
    expect(dropped.closeCode, isNot(WebSocketStatus.goingAway));
    expect(sockets.chat.connections.map((each) => each.isOpen), [false, false]);
  });

  test('a server can turn the app away, then let it in', () async {
    final sockets = await FakeSockets.start();
    sockets.chat.refusing = true;
    await expectLater(connect(chatAddress), throwsA(isA<WebSocketException>()));
    expect(sockets.chat.connections, isEmpty);

    sockets.chat.refusing = false;
    await connect(chatAddress);
    expect(sockets.chat.attempts, 2);
    expect(sockets.chat.connections, hasLength(1));
  });

  test('stopping the servers cuts off the network again', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final before = HttpOverrides.current;
    // Registered first, so it runs after the servers stop.
    addTearDown(() => expect(HttpOverrides.current, same(before)));

    await FakeSockets.start();
    expect(HttpOverrides.current, isNot(same(before)));
  });
}

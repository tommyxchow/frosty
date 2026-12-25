/// A chat server and a 7TV event server on this machine, reached by the app's
/// real addresses over real WebSockets. Also answers every picture the app
/// loads.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Both servers, each reached at the address the app has built in.
class FakeSockets {
  FakeSockets._(this._http);

  final HttpServer _http;

  /// Twitch chat, at `wss://irc-ws.chat.twitch.tv`.
  final chat = FakeSocketServer._('irc-ws.chat.twitch.tv');

  /// Live 7TV emote changes, at `wss://events.7tv.io/v3`.
  final events = FakeSocketServer._('events.7tv.io');

  /// Starts both servers and stops them when the test ends.
  ///
  /// Inside `testWidgets`, call it through `tester.runAsync`.
  static Future<FakeSockets> start() async {
    // Flutter's tests replace every HTTP client too, so theirs has to be first.
    TestWidgetsFlutterBinding.ensureInitialized();
    final listener = _SocketKeeper(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    );
    final sockets = FakeSockets._(HttpServer.listenOn(listener));
    final others = HttpOverrides.current;
    HttpOverrides.global = _Redirect(sockets);

    sockets._http.listen((request) {
      final server = sockets._serverAt(request.uri.pathSegments.first);
      if (server == null) {
        // Everything else the app loads this way is a picture.
        request.response.headers.contentType = ContentType('image', 'png');
        request.response.add(_image);
        unawaited(request.response.close());
        return;
      }
      unawaited(server._answer(request, listener));
    });

    addTearDown(() async {
      HttpOverrides.global = others;
      await sockets._http.close(force: true);
      listener.destroyAll();
    });
    return sockets;
  }

  FakeSocketServer? _serverAt(String host) =>
      [chat, events].where((server) => server.host == host).firstOrNull;

  Uri _localize(Uri url) => Uri(
    scheme: 'http',
    host: InternetAddress.loopbackIPv4.address,
    port: _http.port,
    path: '${url.host}${url.path}',
    query: url.hasQuery ? url.query : null,
  );
}

/// One of the servers in [FakeSockets].
class FakeSocketServer {
  FakeSocketServer._(this.host);

  final String host;

  /// While true, new connections are turned away.
  bool refusing = false;

  /// How many times the app tried to connect, refused tries included.
  int attempts = 0;

  /// Every connection that was let in, oldest first.
  final connections = <FakeConnection>[];

  /// The connection opened last. Throws when the app hasn't connected.
  FakeConnection get latest => connections.last;

  /// Everything the app has sent, over every connection.
  List<String> get received => [
    for (final connection in connections) ...connection.received,
  ];

  /// Sends one frame to the app. A frame can hold several chat lines, split by
  /// `\r\n`.
  void send(String frame) => latest.send(frame);

  Future<void> _answer(HttpRequest request, _SocketKeeper keeper) async {
    attempts++;
    if (refusing) {
      request.response.statusCode = HttpStatus.serviceUnavailable;
      await request.response.close();
      return;
    }
    final socket = keeper.socketFor(request.connectionInfo!.remotePort);
    connections.add(
      FakeConnection._(await WebSocketTransformer.upgrade(request), socket),
    );
  }
}

/// One open connection from the app.
class FakeConnection {
  FakeConnection._(this._webSocket, this._socket) : _zone = Zone.current {
    _webSocket.listen(
      (frame) {
        final line = frame as String;
        if (line.startsWith('PING ')) {
          if (answersPings) {
            _webSocket.add(
              ':tmi.twitch.tv PONG tmi.twitch.tv ${line.substring(5)}\r\n',
            );
          }
        } else {
          received.add(line);
        }
      },
      onDone: () => isOpen = false,
      onError: (_) => isOpen = false,
    );
  }

  final WebSocket _webSocket;
  final Socket _socket;

  // The server runs on the real clock even when a widget test drives it.
  final Zone _zone;

  /// What the app has sent here, in order. The app also asks chat for a sign of
  /// life now and then, which is left out.
  final received = <String>[];

  /// While false, the app's PINGs go unanswered, like on a line that died
  /// without a goodbye.
  bool answersPings = true;

  bool isOpen = true;

  void send(String frame) => _zone.run(() => _webSocket.add(frame));

  /// Says goodbye properly, the way a server does before maintenance.
  void close([int code = WebSocketStatus.normalClosure]) =>
      _zone.run(() => _webSocket.close(code));

  /// Cuts the line with no goodbye, the way a lost network does.
  void drop() => _zone.run(_socket.destroy);
}

/// Sends every connection the app makes outside its API client to this machine,
/// so nothing can reach the real network.
class _Redirect extends HttpOverrides {
  _Redirect(this._sockets);

  final FakeSockets _sockets;

  @override
  HttpClient createHttpClient(SecurityContext? context) => _RedirectClient(
    _sockets,
    super.createHttpClient(context)..findProxy = (_) => 'DIRECT',
  );
}

class _RedirectClient implements HttpClient {
  _RedirectClient(this._sockets, this._local);

  final FakeSockets _sockets;
  final HttpClient _local;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      _local.openUrl(method, _sockets._localize(url));

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  set autoUncompress(bool value) => _local.autoUncompress = value;

  @override
  void close({bool force = false}) => _local.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// One see-through pixel.
final _image = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9'
  'awAAAABJRU5ErkJggg==',
);

/// Remembers the raw sockets so a connection can be cut without a goodbye.
class _SocketKeeper extends Stream<Socket> implements ServerSocket {
  _SocketKeeper(this._server);

  final ServerSocket _server;
  final _sockets = <int, Socket>{};

  Socket socketFor(int remotePort) => _sockets[remotePort]!;

  void destroyAll() {
    for (final socket in _sockets.values) {
      socket.destroy();
    }
  }

  @override
  InternetAddress get address => _server.address;

  @override
  int get port => _server.port;

  @override
  Future<ServerSocket> close() => _server.close();

  @override
  StreamSubscription<Socket> listen(
    void Function(Socket event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _server
      .map((socket) => _sockets[socket.remotePort] = socket)
      .listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );
}

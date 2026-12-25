/// The real chat store, talking to a chat server on this machine over a real
/// WebSocket.
///
/// A small cut of `test/support` on the test-sweep branch. Once that is merged,
/// its `FakeSockets` and `withApp` can replace this file.
library;

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
// Firebase publishes its test setup only from here.
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart'
    show CoreInitializeResponse, MockFirebaseApp, TestFirebaseCoreHostApi;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/apis/bttv_api.dart';
import 'package:frosty/apis/ffz_api.dart';
import 'package:frosty/apis/seventv_api.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/models/user.dart';
import 'package:frosty/screens/channel/chat/details/chat_details_store.dart';
import 'package:frosty/screens/channel/chat/stores/chat_assets_store.dart';
import 'package:frosty/screens/channel/chat/stores/chat_store.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:frosty/screens/settings/stores/user_store.dart';
import 'package:frosty/stores/global_assets_store.dart';
import 'package:mobx/mobx.dart' hide when;
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

const welcome = ':tmi.twitch.tv 001 willow :Welcome, GLHF!';

/// What Twitch says about you when you join, and with an [id] when it has a
/// message of yours.
String userState({String? id}) =>
    '@color=#1E90FF;display-name=Willow;${id == null ? '' : 'id=$id;'}mod=0 '
    ':tmi.twitch.tv USERSTATE #mapletree';

/// Opens MapleTree's chat, signed in as Willow, and runs [body] in it.
Future<void> withChat(
  WidgetTester tester,
  Future<void> Function(FakeChat chat) body, {
  Map<String, dynamic> settings = const {},
}) async {
  SharedPreferences.setMockInitialValues({});
  await _fakeFirebase();
  final chat = FakeChat._(tester, SettingsStore.fromJson(settings));
  await tester.runAsync(chat._startServer);
  final test = Zone.current;
  final done = Completer<void>();
  // The socket package reports a failed connection a second time, where nothing
  // listens.
  runZonedGuarded(
    () => body(chat).then(done.complete, onError: done.completeError),
    (error, stack) => error is WebSocketChannelException
        ? printOnFailure('$error')
        : test.handleUncaughtError(error, stack),
    // The app's own logging only matters when a test fails.
    zoneSpecification: ZoneSpecification(
      print: (_, _, _, line) {
        if (line.startsWith('Chat error:')) chat._failures++;
        printOnFailure(line);
      },
    ),
  );
  try {
    await done.future;
  } finally {
    chat.leave();
    await tester.runAsync(chat._stopServer);
    // Long enough for a closed socket's own timers to end.
    await tester.pump(const Duration(minutes: 3));
  }
}

class FakeChat {
  FakeChat._(this.tester, this.settings);

  final WidgetTester tester;
  final SettingsStore settings;
  final isLoggedIn = Observable(true);
  UserTwitch? details = const UserTwitch(
    '9001',
    'willow',
    'Willow',
    'https://example.com/w.png',
  );
  final offline = _Offline();

  late final HttpServer _server;
  final _sockets = <Socket>[];

  /// While true, the server turns away every new connection.
  bool refusing = false;

  /// Set this to keep new connections half open until it completes.
  Completer<void>? stalled;

  /// While false, the server takes what the app sends and says nothing back,
  /// like a line that died without a goodbye.
  bool answersPings = true;

  /// How many times the app asked 7TV for live emote changes.
  int sevenTVTries = 0;

  /// How many times the app tried to connect.
  int tries = 0;
  var _refused = 0;
  var _stalls = 0;

  /// Failed tries the app has noticed, by its own log.
  var _failures = 0;

  /// What the app has sent over each line, oldest line first.
  final lines = <List<String>>[];
  final _webSockets = <WebSocket>[];

  /// The messages Twitch got, over every line.
  List<String> get messagesReceived => [
    for (final line in lines)
      for (final command in line)
        if (command.contains('PRIVMSG')) command,
  ];

  /// How many lines are open.
  int get open => _webSockets.where((line) => line.closeCode == null).length;

  late final store = _openStore();
  var _hasLeft = false;

  /// The text of every line in the chat, with anything not yet drawn.
  List<String?> get shown => [
    for (final message in [...store.messages, ...store.messageBuffer])
      message.message,
  ];

  /// Opens the chat and waits until it has joined.
  Future<void> join() async {
    store;
    await welcomeLine(1);
  }

  /// Waits for the app's line number [count], then lets it in. The app gets
  /// [within] on its own clock to open it.
  Future<void> welcomeLine(int count, {Duration within = Duration.zero}) async {
    const step = Duration(seconds: 1);
    for (var left = within; left > Duration.zero; left -= step) {
      if (lines.length >= count) break;
      await wait(step);
    }
    await until(
      () => lines.length >= count && lines[count - 1].length >= 4,
      'line $count',
    );
    say(welcome);
    say(userState());
    await catchUp();
  }

  /// Sends [line] to the app over the newest line.
  void say(String line) =>
      Zone.root.run(() => _webSockets.last.add('$line\r\n'));

  void type(String text) {
    store.textController.text = text;
    store.sendMessage(text);
  }

  /// Cuts the newest line with no goodbye.
  Future<void> drop() async {
    Zone.root.run(_sockets.last.destroy);
    await until(() => !store.isConnected, 'the app to notice');
  }

  /// Cuts the line and turns away every try to come back.
  Future<void> goOffline() async {
    refusing = true;
    await drop();
    await _settle();
  }

  /// Lets [time] go by, with every try answered at the moment it is made.
  Future<void> wait(Duration time) async {
    const step = Duration(seconds: 1);
    for (var left = time; left > Duration.zero; left -= step) {
      await tester.pump(step);
      await _settle();
    }
  }

  Future<void> _settle() => until(
    () =>
        tries == _opened &&
        _failures >= _refused &&
        // The app's clock must not run ahead of a line that is opening.
        lines.length >= tries - _refused - _stalls &&
        (lines.isEmpty || lines.last.any((line) => line.startsWith('JOIN'))),
    'the app to hear back',
  );

  /// Puts the app in the background and opens it again.
  Future<void> leaveAppAndReturn() async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await _settle();
  }

  void logOut() => runInAction(() => isLoggedIn.value = false);

  void leave() {
    if (_hasLeft) return;
    _hasLeft = true;
    store.dispose();
  }

  /// Waits until the app and the server have read all that was sent.
  Future<void> catchUp() async {
    int pongs() => lines.last.where((line) => line.startsWith('PONG')).length;
    final before = pongs();
    say('PING :tmi.twitch.tv');
    await until(() => pongs() > before, 'the app to catch up');
  }

  /// Lets real sockets talk until [done]. The app's own clock stands still.
  Future<void> until(bool Function() done, String what) async {
    final patience = Stopwatch()..start();
    while (!done()) {
      if (patience.elapsed > const Duration(seconds: 5)) {
        throw TestFailure('Gave up waiting for $what');
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
      await tester.pump(Duration.zero);
    }
  }

  Future<void> _startServer() async {
    final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server = HttpServer.listenOn(_Keeper(listener, _sockets));
    // Dart keeps one client for every WebSocket, so it has to ask each time
    // which server is up.
    _port = _server.port;
    _opened = 0;
    HttpOverrides.global = _Redirect();
    _server.listen((request) async {
      if (request.uri.path != '/irc-ws.chat.twitch.tv') {
        sevenTVTries++;
        request.response.statusCode = HttpStatus.notFound;
        return unawaited(request.response.close());
      }
      tries++;
      if (refusing) {
        _refused++;
        request.response.statusCode = HttpStatus.serviceUnavailable;
        return unawaited(request.response.close());
      }
      if (stalled case final stalled?) {
        _stalls++;
        await stalled.future;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      final received = <String>[];
      _webSockets.add(socket);
      lines.add(received);
      socket.listen((frame) {
        final command = frame as String;
        received.add(command);
        if (answersPings && command.startsWith('PING ')) {
          socket.add(
            ':tmi.twitch.tv PONG tmi.twitch.tv ${command.substring(5)}\r\n',
          );
        }
      }, onError: (_) {});
    });
  }

  Future<void> _stopServer() async {
    for (final socket in _sockets) {
      socket.destroy();
    }
    await _server.close(force: true);
  }

  ChatStore _openStore() {
    final dio = Dio()..httpClientAdapter = offline;
    final twitchApi = TwitchApi(dio);
    final bttvApi = BTTVApi(dio);
    final ffzApi = FFZApi(dio);
    final sevenTVApi = SevenTVApi(dio);
    final user = _User();
    when(() => user.details).thenAnswer((_) => details);
    when(() => user.blockedUsers).thenReturn(ObservableList());
    when(user.refreshModeratedChannels).thenAnswer((_) async {});
    final auth = _Auth();
    when(() => auth.user).thenReturn(user);
    when(() => auth.isLoggedIn).thenAnswer((_) => isLoggedIn.value);
    when(() => auth.signIns).thenReturn(0);
    when(() => auth.token).thenReturn('FAKE-TOKEN');
    when(() => auth.headersTwitch).thenReturn(const {});
    return ChatStore(
      twitchApi: twitchApi,
      auth: auth,
      settings: settings,
      channelId: '2002',
      channelName: 'mapletree',
      displayName: 'MapleTree',
      chatDetailsStore: ChatDetailsStore(
        twitchApi: twitchApi,
        channelName: 'mapletree',
      ),
      assetsStore: ChatAssetsStore(
        twitchApi: twitchApi,
        bttvApi: bttvApi,
        ffzApi: ffzApi,
        sevenTVApi: sevenTVApi,
        globalAssetsStore: GlobalAssetsStore(
          twitchApi: twitchApi,
          bttvApi: bttvApi,
          ffzApi: ffzApi,
          sevenTVApi: sevenTVApi,
        ),
      ),
    );
  }
}

class _User extends Mock implements UserStore {}

class _Auth extends Mock implements AuthStore {}

/// Lets no request through but the ones in [answers], and keeps the address of each.
class _Offline implements HttpClientAdapter {
  final asked = <Uri>[];

  /// Set this to keep every request waiting until it completes.
  Completer<void>? hold;

  /// The requests that do get through, by address, with their JSON.
  final answers = <String, String>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    asked.add(options.uri);
    await hold?.future;
    if (answers['${options.uri}'] case final answer?) {
      return ResponseBody.fromString(
        answer,
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    throw DioException.connectionError(
      requestOptions: options,
      reason: 'offline',
    );
  }

  @override
  void close({bool force = false}) {}
}

/// The port of the server that is up now, and how often the app went to it.
late int _port;
var _opened = 0;

class _Redirect extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _RedirectClient(
    super.createHttpClient(context)..findProxy = (_) => 'DIRECT',
  );
}

/// Sends every connection to this machine, so nothing reaches the network.
class _RedirectClient extends Fake implements HttpClient {
  _RedirectClient(this._client);

  final HttpClient _client;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    if (url.host == 'irc-ws.chat.twitch.tv') _opened++;
    return _client.openUrl(
      method,
      Uri.parse('http://127.0.0.1:$_port/${url.host}'),
    );
  }

  @override
  set autoUncompress(bool value) {}

  @override
  void close({bool force = false}) {}
}

/// Remembers the raw sockets, so a line can be cut without a goodbye.
class _Keeper extends Stream<Socket> implements ServerSocket {
  _Keeper(this._server, this._sockets);

  final ServerSocket _server;
  final List<Socket> _sockets;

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
      .map((socket) {
        _sockets.add(socket);
        return socket;
      })
      .listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );
}

/// How many errors the app has reported.
int crashReports = 0;

/// Crash reports go nowhere.
Future<void> _fakeFirebase() async {
  TestFirebaseCoreHostApi.setUp(_FirebaseCore());
  if (Firebase.apps.isEmpty) await Firebase.initializeApp();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final method in ['recordError', 'log', 'setCustomKey']) {
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.firebase_crashlytics_platform_interface.'
      'FirebaseCrashlyticsHostApi.$method',
      (_) async {
        if (method == 'recordError') crashReports++;
        return const StandardMessageCodec().encodeMessage([null]);
      },
    );
  }
}

class _FirebaseCore extends MockFirebaseApp {
  @override
  Future<List<CoreInitializeResponse>> initializeCore() async => [
    for (final app in await super.initializeCore())
      app
        ..pluginConstants = {
          'plugins.flutter.io/firebase_crashlytics': {
            'isCrashlyticsCollectionEnabled': true,
          },
        },
  ];
}

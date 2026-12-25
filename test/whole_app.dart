/// Starts the app the way the phone does, from its first line.
library;

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
// Firebase publishes the class to fake only from here.
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/firebase_core_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/main.dart' as frosty;
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:provider/provider.dart';

import 'screens/settings/stores/fake_twitch.dart';
import 'support/test_app.dart';

/// The app after [startWholeApp], with its own stores.
class WholeApp {
  WholeApp._(
    this._tester,
    this.errors,
    this.onDrawingError,
    this.onBackgroundError,
  );

  final WidgetTester _tester;

  /// What the app does with an error nobody caught.
  final FlutterExceptionHandler onDrawingError;
  final bool Function(Object error, StackTrace stack) onBackgroundError;

  /// What nobody caught, like what stopped it from opening. A test that expects
  /// one clears it, any other fails the test at the end.
  final List<Object> errors;

  bool get isOpen => find.byType(frosty.MyApp).evaluate().isNotEmpty;

  BuildContext get _context => _tester.element(find.byType(Navigator).first);
  AuthStore get auth => _context.read<AuthStore>();
  SettingsStore get settings => _context.read<SettingsStore>();
}

/// Starts the app on [app]'s phone, with [twitch] behind its requests. Returns
/// once it is open, or as far as it gets without time passing.
Future<WholeApp> startWholeApp(
  WidgetTester tester,
  TestApp app,
  FakeTwitch twitch,
) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = phonePortrait;
  addTearDown(tester.view.reset);

  await tester.runAsync(loadAppFont);

  final sockets = HttpOverrides.current!;
  HttpOverrides.global = _ToFakeTwitch(twitch, sockets);
  addTearDown(() => HttpOverrides.global = sockets);

  Firebase.delegatePackingProperty = _StartedFirebase();
  addTearDown(() => Firebase.delegatePackingProperty = null);

  final testDrawing = FlutterError.onError;
  final testBackground = PlatformDispatcher.instance.onError;
  final errors = <Object>[];
  addTearDown(() => expect(errors, isEmpty));
  runZonedGuarded(frosty.main, (error, _) => errors.add(error));
  // Reading and tidying the picture cache uses the real disk.
  for (var i = 0; i < 50; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(Duration.zero);
  }

  final whole = WholeApp._(
    tester,
    errors,
    FlutterError.onError!,
    PlatformDispatcher.instance.onError!,
  );
  // From here a mistake in drawing fails the test, as usual.
  FlutterError.onError = testDrawing;
  PlatformDispatcher.instance.onError = testBackground;
  return whole;
}

/// The Firebase that `fakePhone` started, whatever project the app names.
class _StartedFirebase extends FirebasePlatform {
  final _real = FirebasePlatform.instance;

  @override
  List<FirebaseAppPlatform> get apps => _real.apps;

  @override
  Future<FirebaseAppPlatform> initializeApp({
    String? name,
    FirebaseOptions? options,
  }) async => _real.app();

  @override
  FirebaseAppPlatform app([String name = defaultFirebaseAppName]) =>
      _real.app(name);
}

/// The app builds its own HTTP client, so its requests are caught one level
/// down and handed to the same fake servers.
class _ToFakeTwitch extends HttpOverrides {
  _ToFakeTwitch(this._twitch, this._sockets);

  final FakeTwitch _twitch;
  final HttpOverrides _sockets;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _Client(_twitch, _sockets.createHttpClient(context));
}

class _Client implements HttpClient {
  _Client(this._twitch, this._sockets);

  final FakeTwitch _twitch;
  final HttpClient _sockets;

  static const _socketHosts = ['irc-ws.chat.twitch.tv', 'events.7tv.io'];

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    if (_socketHosts.contains(url.host)) return _sockets.openUrl(method, url);
    final request = _Request(
      _twitch,
      RequestOptions(method: method, path: '$url'),
    );
    // With no network a phone fails to connect, before anything is sent.
    if (_twitch.offline) await request.close();
    return request;
  }

  @override
  void noSuchMethod(Invocation invocation) {}
}

class _Request implements HttpClientRequest {
  _Request(this._twitch, this._options);

  final FakeTwitch _twitch;
  final RequestOptions _options;
  final _body = <int>[];

  @override
  late final HttpHeaders headers = _Headers(_options.headers);

  @override
  Future<void> addStream(Stream<List<int>> stream) =>
      stream.forEach(_body.addAll);

  @override
  Future<HttpClientResponse> close() async {
    try {
      final reply = await _twitch.fetch(
        _options,
        Stream.value(Uint8List.fromList(_body)),
        null,
      );
      return _Response(reply);
    } on DioException catch (e) {
      throw SocketException('${e.message}');
    }
  }

  @override
  void noSuchMethod(Invocation invocation) {}
}

class _Headers implements HttpHeaders {
  _Headers(this._values);

  final Map<String, dynamic> _values;

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      _values[name] = value;

  @override
  void forEach(void Function(String name, List<String> values) action) =>
      _values.forEach((name, values) => action(name, values as List<String>));

  @override
  void noSuchMethod(Invocation invocation) {}
}

class _Response extends StreamView<List<int>> implements HttpClientResponse {
  _Response(this._reply) : super(_reply.stream);

  final ResponseBody _reply;

  @override
  int get statusCode => _reply.statusCode;

  @override
  late final HttpHeaders headers = _Headers({..._reply.headers});

  @override
  bool get isRedirect => false;

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  String get reasonPhrase => '';

  @override
  int get contentLength => -1;

  @override
  bool get persistentConnection => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

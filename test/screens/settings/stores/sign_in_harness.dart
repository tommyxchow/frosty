/// A real [AuthStore] on a made-up phone, talking to a made-up Twitch through
/// the app's own interceptors.
///
/// Cut down from `fake_phone.dart` and `fake_twitch.dart` on the
/// `tommyxchow/test-sweep` and `tommyxchow/test-sign-in` branches. Drop it once
/// those are merged.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
// Firebase publishes its test setup only from here.
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart'
    show CoreInitializeResponse, MockFirebaseApp, TestFirebaseCoreHostApi;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/apis/twitch_auth_interceptor.dart';
import 'package:frosty/apis/unauthorized_interceptor.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';

/// Who a token belongs to and what it may do. A guest's token has no [id].
typedef Account = ({String? id, List<String> scopes});

const guest = (id: null, scopes: <String>[]);

class SignInHarness implements HttpClientAdapter {
  SignInHarness._(this.saved, this.accounts);

  /// Starts with [saved] in the phone's secure storage and [accounts] as the
  /// tokens Twitch knows.
  static Future<SignInHarness> start({
    Map<String, String> saved = const {},
    required Map<String, Account> accounts,
  }) async {
    final harness = SignInHarness._({...saved}, {...accounts});
    await _fakeFirebase();
    _fakeChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
      harness._answerStorage,
    );
    _fakeChannel('frosty/cookie_extractor', (_) => null);

    final dio = Dio()..httpClientAdapter = harness;
    harness.auth = AuthStore(
      twitchApi: TwitchApi(dio),
      now: () => harness.now,
    );
    dio.interceptors
      ..add(TwitchAuthInterceptor(harness.auth))
      ..add(UnauthorizedInterceptor(harness.auth));
    return harness;
  }

  late final AuthStore auth;

  /// The time on the phone's clock.
  var now = DateTime.utc(2026, 12, 25, 12);

  /// What the phone's secure storage holds right now.
  final Map<String, String> saved;

  final Map<String, Account> accounts;

  /// While true nothing gets through, like in a tunnel.
  bool offline = false;

  /// While set, Twitch answers every request with this status.
  int? failingWith;

  /// Answers that wait for something before they arrive, by what was asked,
  /// like `{'/validate as FAKE-WILLOW': wait}`.
  final held = <String, Future<void>>{};

  /// What Twitch was asked, like `/validate as FAKE-WILLOW`.
  final asked = <String>[];

  Object? _answerStorage(MethodCall call) {
    final arguments = call.arguments as Map;
    final key = arguments['key'] as String;
    switch (call.method) {
      case 'read':
        return saved[key];
      case 'write':
        saved[key] = arguments['value'] as String;
      case 'delete':
        saved.remove(key);
    }
    return null;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path.replaceFirst(RegExp('^/(oauth2|helix)'), '');
    final token = '${options.headers['Authorization']}'.replaceFirst(
      'Bearer ',
      '',
    );
    asked.add(offline ? '$path offline' : '$path as $token');
    if (offline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    }
    final failure = failingWith;
    final (status, body) = failure == null
        ? _answer(path, token)
        : (failure, <String, Object?>{});
    await held['$path as $token'];
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  (int, Map<String, Object?>) _answer(String path, String token) {
    if (path == '/token') {
      accounts['FAKE-NEW-GUEST'] = guest;
      return (200, {'access_token': 'FAKE-NEW-GUEST'});
    }
    final account = accounts[token];
    if (account == null) return (401, {'message': 'FAKE-ERROR'});
    return switch (path) {
      '/validate' => (200, {'user_id': account.id, 'scopes': account.scopes}),
      '/users' => (
        200,
        {
          'data': [
            {
              'id': account.id,
              'login': 'login-${account.id}',
              'display_name': 'Name ${account.id}',
              'profile_image_url': 'https://example.com/${account.id}.png',
            },
          ],
        },
      ),
      '/moderation/channels' => (
        200,
        {
          'data': [
            {'broadcaster_id': '2002'},
          ],
          'pagination': <String, String>{},
        },
      ),
      _ => (200, {'data': <Object>[], 'pagination': <String, String>{}}),
    };
  }

  @override
  void close({bool force = false}) {}
}

extension FinishWork on WidgetTester {
  /// Lets the app finish what it started, without moving its clock.
  Future<void> settleRequests() async {
    for (var i = 0; i < 50; i++) {
      await pump(Duration.zero);
    }
  }
}

TestDefaultBinaryMessenger get _messenger =>
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

void _fakeChannel(String name, Object? Function(MethodCall call) answer) {
  final channel = MethodChannel(name);
  _messenger.setMockMethodCallHandler(channel, (call) async => answer(call));
  addTearDown(() => _messenger.setMockMethodCallHandler(channel, null));
}

/// The store labels crash reports with who is signed in, so it needs a
/// Crashlytics that accepts them.
Future<void> _fakeFirebase() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestFirebaseCoreHostApi.setUp(_FirebaseCore());
  if (Firebase.apps.isEmpty) await Firebase.initializeApp();
  for (final method in ['log', 'setCustomKey', 'setUserIdentifier']) {
    final channel = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.firebase_crashlytics_platform_interface.'
      'FirebaseCrashlyticsHostApi.$method',
      const _PigeonCodec(),
    );
    _messenger.setMockDecodedMessageHandler<Object?>(
      channel,
      (_) async => [null],
    );
    addTearDown(
      () => _messenger.setMockDecodedMessageHandler<Object?>(channel, null),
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

/// Reads the plugin's generated message types as plain lists, so this doesn't
/// depend on its private classes.
class _PigeonCodec extends StandardMessageCodec {
  const _PigeonCodec();

  @override
  Object? readValueOfType(int type, ReadBuffer buffer) =>
      type >= 129 ? readValue(buffer) : super.readValueOfType(type, buffer);
}

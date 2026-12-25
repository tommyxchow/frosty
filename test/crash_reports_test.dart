import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
// Comes with firebase_core, which has no test helpers of its own.
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/crash_reports.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:mobx/mobx.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

const _secret = 'FAKE-SECRET';
const _channel =
    'dev.flutter.pigeon.firebase_crashlytics_platform_interface'
    '.FirebaseCrashlyticsHostApi.recordError';

class _FirebaseCore extends MockFirebaseApp {
  @override
  Future<List<CoreInitializeResponse>> initializeCore() async => [
    CoreInitializeResponse(
      name: defaultFirebaseAppName,
      options: await optionsFromResource(),
      pluginConstants: {
        'plugins.flutter.io/firebase_crashlytics': {
          'isCrashlyticsCollectionEnabled': true,
        },
      },
    ),
  ];
}

class _TestApiClient extends BaseApiClient {
  _TestApiClient(Dio dio) : super(dio, 'https://api.test.com');
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  // What the Crashlytics plugin hands to the phone, as text.
  final reports = <String>[];

  setUpAll(() async {
    TestFirebaseCoreHostApi.setUp(_FirebaseCore());
    await Firebase.initializeApp();
  });

  setUp(() {
    reports.clear();
    messenger.setMockMessageHandler(_channel, (data) async {
      reports.add(
        utf8.decode(data!.buffer.asUint8List(), allowMalformed: true),
      );
      return const StandardMessageCodec().encodeMessage([null]);
    });
  });

  tearDown(() => messenger.setMockMessageHandler(_channel, null));

  Future<String> onlyReport() async {
    await pumpEventQueue();
    return reports.single;
  }

  group('a failed request', () {
    late DioAdapter adapter;
    late _TestApiClient client;

    setUp(() {
      final dio = Dio();
      adapter = DioAdapter(dio: dio, matcher: const UrlRequestMatcher());
      client = _TestApiClient(dio);
    });

    Future<String> reportFor(String endpoint) async {
      await expectLater(
        client.post<JsonMap>(
          endpoint,
          queryParameters: {'key': _secret},
          headers: {'Authorization': 'Bearer $_secret'},
          data: {'key': _secret},
        ),
        throwsA(isA<ApiException>()),
      );
      return onlyReport();
    }

    test('reports only the method, host, and path of the address', () async {
      const endpoint = '/token?typed=$_secret#$_secret';
      adapter.onPost(
        'https://api.test.com$endpoint',
        (server) => server.reply(500, null),
      );

      final report = await reportFor(endpoint);
      expect(report, contains('POST api.test.com/token'));
      expect(report, contains('ServerException'));
      expect(report, isNot(contains(_secret)));
    });

    test('leaves out what the server said', () async {
      adapter.onPost(
        'https://api.test.com/token',
        (server) => server.reply(418, {'message': 'Bad key $_secret'}),
      );

      final report = await reportFor('/token');
      expect(report, contains('418'));
      expect(report, isNot(contains(_secret)));
    });

    test('leaves out the message of an unexpected error', () async {
      adapter.onPost(
        'https://api.test.com/token',
        (server) => server.throws(
          0,
          DioException(
            requestOptions: RequestOptions(),
            message: 'Failed at https://api.test.com/token?key=$_secret',
          ),
        ),
      );

      expect(await reportFor('/token'), isNot(contains(_secret)));
    });
  });

  group('an error', () {
    final address = Uri.parse('https://api.test.com/token?key=$_secret');

    final errors = <Object, String>{
      HttpException('Connection closed', uri: address): 'HttpException',
      const FormatException('Unexpected character', '{"key":"$_secret"}'):
          'FormatException',
      ArgumentError.value(_secret, 'key'): 'ArgumentError',
      StateError('Could not load $address'): 'StateError',
      PlatformException(
        code: 'LOAD_ERROR',
        message: 'Could not load $address',
        details: 'Authorization: OAuth $_secret',
      ): 'PlatformException LOAD_ERROR',
      // Some iPhone plugins put the whole error where the code goes.
      PlatformException(code: 'Error Code=-1 {URL=$address}'):
          'PlatformException',
      DioException(
        requestOptions: RequestOptions(path: '$address'),
        type: DioExceptionType.connectionError,
        message: 'Could not reach $address',
      ): 'DioException connectionError',
      SocketException(
        'Failed to reach $address',
        osError: const OSError('Connection refused', 111),
      ): 'SocketException OS Error: Connection refused, errno = 111',
      WebSocketChannelException.from(WebSocketException('No $address')):
          'WebSocketException',
      WebSocketChannelException('No $address'): 'WebSocketChannelException',
      MobXCaughtException(
        StateError('Bad $address'),
        stackTrace: StackTrace.empty,
      ): 'StateError',
    };

    errors.forEach((error, expected) {
      test(
        '${error.runtimeType} keeps what went wrong, not its message',
        () async {
          reportError(error, StackTrace.current, reason: 'Load failed');

          final report = await onlyReport();
          expect(report, contains(expected));
          expect(report, contains('Load failed'));
          expect(report, isNot(contains(_secret)));
        },
      );
    });

    test('keeps the text Dart writes itself', () async {
      final errors = <Object>[];
      for (final fail in [
        () => (jsonDecode('{"key":"$_secret"}') as JsonMap)['key'] as int,
        () => <int>[][3],
      ]) {
        try {
          fail();
        } catch (e) {
          errors.add(e);
        }
      }
      for (final error in errors) {
        reportError(error, StackTrace.current);
      }

      await pumpEventQueue();
      expect(reports, hasLength(2));
      expect(reports.first, contains("type 'String' is not a subtype"));
      expect(reports.first, isNot(contains(_secret)));
      expect(reports.last, contains('RangeError'));
      expect(reports.last, contains('3'));
    });
  });

  group('a Flutter error', () {
    late final DebugPrintCallback originalDebugPrint;

    setUpAll(() {
      originalDebugPrint = debugPrint;
      debugPrint = (_, {wrapWidth}) {};
    });
    tearDownAll(() => debugPrint = originalDebugPrint);

    test('leaves out its message and details', () async {
      reportFlutterError(
        FlutterErrorDetails(
          exception: Exception('No image at https://test.com?key=$_secret'),
          stack: StackTrace.current,
          context: ErrorDescription('resolving an image codec'),
          informationCollector: () => [
            ErrorDescription('Image provider: https://test.com?key=$_secret'),
          ],
        ),
        fatal: false,
      );

      final report = await onlyReport();
      expect(report, contains('resolving an image codec'));
      expect(report, isNot(contains(_secret)));
    });

    test('keeps the summary Flutter writes, not what follows it', () async {
      reportFlutterError(
        FlutterErrorDetails(
          exception: FlutterError(
            'A RenderFlex overflowed by 42 pixels.\nIt holds $_secret',
          ),
        ),
        fatal: false,
      );

      final report = await onlyReport();
      expect(report, contains('A RenderFlex overflowed by 42 pixels.'));
      expect(report, isNot(contains(_secret)));
    });
  });

  // The stores that report errors need a phone, so this checks they go through
  // here. A direct call would send the error's own message.
  test('no other file sends an error to Crashlytics itself', () {
    final direct = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .where(
          (file) => file.readAsStringSync().contains(
            RegExp(r'\.record(Error|Flutter(Fatal)?Error)\b'),
          ),
        )
        .map((file) => file.uri.pathSegments.last);

    expect(direct, ['crash_reports.dart']);
  });
}

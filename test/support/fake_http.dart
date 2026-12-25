/// The app's own HTTP client with made-up servers behind it.
library;

import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/apis/dio_client.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';

import 'fake_phone.dart';

/// Builds the client on its own, for a test of an API or a parser.
Future<FakeHttp> fakeHttp() async {
  await fakeFirebase();
  return FakeHttp();
}

class FakeHttp {
  /// Needs [fakeFirebase] first, since the app times every request.
  FakeHttp() {
    mock = DioAdapter(dio: dio);
    dio.httpClientAdapter = _Recorder(this);
  }

  /// The same client the app builds, with its headers and timeouts.
  final dio = DioClient.createClient();

  /// Where a test says what a server answers, by full URL. The last answer to
  /// a URL wins. A request that nobody answers fails with an error the app
  /// can't explain, and its URL is printed when the test fails.
  late final DioAdapter mock;

  /// While true, no request gets through, like a phone in flight mode.
  bool offline = false;

  /// Every request as it left the app, in order, answered or not.
  final requests = <RequestOptions>[];

  /// The requests to [url], ignoring their query.
  List<RequestOptions> requestsTo(String url) => [
    for (final request in requests)
      if ('${request.uri}'.split('?').first == url) request,
  ];
}

class _Recorder implements HttpClientAdapter {
  _Recorder(this._http);

  final FakeHttp _http;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    _http.requests.add(options);
    if (_http.offline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    }
    try {
      return await _http.mock.fetch(options, requestStream, cancelFuture);
    } on AssertionError {
      printOnFailure('Nobody answered ${options.method} ${options.uri}');
      rethrow;
    }
  }

  @override
  void close({bool force = false}) => _http.mock.close(force: force);
}

/// The app's own HTTP client with made-up servers behind it.
library;

import 'dart:typed_data';

import 'package:dio/dio.dart';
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
    dio.httpClientAdapter = _Recorder(mock, requests);
  }

  /// The same client the app builds, with its headers and timeouts.
  final dio = DioClient.createClient();

  /// Where a test says what a server answers, by full URL. A request nobody
  /// answers fails the way a dead network does.
  late final DioAdapter mock;

  /// Every request as it left the app, in order, answered or not.
  final requests = <RequestOptions>[];

  /// The requests to [url], ignoring their query.
  List<RequestOptions> requestsTo(String url) => [
    for (final request in requests)
      if ('${request.uri}'.split('?').first == url) request,
  ];
}

class _Recorder implements HttpClientAdapter {
  _Recorder(this._next, this._requests);

  final HttpClientAdapter _next;
  final List<RequestOptions> _requests;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    _requests.add(options);
    return _next.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) => _next.close(force: force);
}

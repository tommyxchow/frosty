import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/apis/dio_client.dart';

import '../support/cases.dart';
import '../support/fake_phone.dart';
import '../support/records.dart';
import 'api_cases.dart';

class _Service extends BaseApiClient {
  _Service(super.dio, super.baseUrl);
}

/// The other API tests make up how a connection fails. These cases use real
/// connections on this computer, so they show what the failures really are.
void main() {
  final log = debugPrint;
  setUp(
    () => debugPrint = (message, {wrapWidth}) => printOnFailure('$message'),
  );
  tearDown(() => debugPrint = log);

  runCases('api/connections', (c) async {
    final firebase = await fakeFirebase();
    // Flutter's tests answer every real request with a 400 unless told not to.
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);

    final Json does = (c.given as Json)['server'];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final address = 'http://${server.address.host}:${server.port}';
    addTearDown(() => server.close(force: true));
    if (does['listens'] == false) await server.close();
    server.listen((request) => _answer(request, does));

    final dio = DioClient.createClient();
    addTearDown(() => dio.close(force: true));
    if (does.containsKey('silent')) {
      dio.options.receiveTimeout = const Duration(milliseconds: 1);
    }

    final ending = await _Service(dio, address)
        .get<Json>('/0')
        .then<Json>(
          (reply) => {'result': reply},
          onError: (Object e) => {'error': describeError(e)},
        );

    expect({...ending, 'reported': firebase.errors.isNotEmpty}, c.then);
  });
}

Future<void> _answer(HttpRequest request, Json does) async {
  final response = request.response;
  final hop = int.parse(request.uri.path.substring(1));
  if (does.containsKey('silent')) return;
  if (does['hangsUp'] case final String moment) {
    final socket = await response.detachSocket(writeHeaders: false);
    if (moment == 'halfway') {
      socket.write(
        'HTTP/1.1 200 OK\r\n'
        'content-type: application/json\r\n'
        'content-length: 500\r\n\r\n'
        '{"tree": ',
      );
      await socket.flush();
    }
    socket.destroy();
    return;
  }
  if (hop < (does['sendsOn'] as int? ?? 0)) {
    await response.redirect(Uri(path: '/${hop + 1}'));
    return;
  }
  response.headers.contentType = ContentType.json;
  response.write(jsonEncode(does['replies']));
  await response.close();
}

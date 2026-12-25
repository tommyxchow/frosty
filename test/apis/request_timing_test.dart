import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/cases.dart';
import '../support/records.dart';
import 'api_cases.dart';

void main() {
  runCases('api/request_timing', (c) async {
    Json? started;
    Json? finished;

    await play(
      c.given as Json,
      beforeCall: () {
        _listen('startHttpMetric', (arguments) {
          final [url as String, method as int] = arguments.single! as List;
          expect(started, isNull, reason: 'One request is timed once');
          started = {
            'url': url,
            'method': HttpMethod.values[method].name.toUpperCase(),
          };
          return 7;
        });
        _listen('stopHttpMetric', (arguments) {
          final [timer as int, about as List] = arguments;
          expect(timer, 7);
          finished = {'status': ?about.first};
          return null;
        });
      },
    );

    expect({'started': started, 'finished': finished}, c.then);
  });
}

void _listen(String method, Object? Function(List<Object?> arguments) answer) {
  final channel = BasicMessageChannel<Object?>(
    'dev.flutter.pigeon.firebase_performance_platform_interface.'
    'FirebasePerformanceHostApi.$method',
    const _AnyType(),
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockDecodedMessageHandler<Object?>(
    channel,
    (message) async => [answer(message! as List)],
  );
  addTearDown(
    () => messenger.setMockDecodedMessageHandler<Object?>(channel, null),
  );
}

/// Reads the plugin's own message types as plain lists.
class _AnyType extends StandardMessageCodec {
  const _AnyType();

  @override
  Object? readValueOfType(int type, ReadBuffer buffer) =>
      type >= 129 ? readValue(buffer) : super.readValueOfType(type, buffer);
}

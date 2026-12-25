/// Errors that nobody in the app handles. On a phone they end up in the crash
/// reports, and in a test the first one ends it.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// Runs [body] and hands each error nobody caught to [onUncaught]. What [body]
/// itself throws is passed on, so a failed check still fails the test.
///
/// [zone] can watch more, like the timers that are started.
Future<void> catchingUncaught(
  Future<void> Function() body,
  void Function(Object error, StackTrace stack) onUncaught, {
  ZoneSpecification? zone,
}) {
  final done = Completer<void>();
  runZonedGuarded(
    () async {
      try {
        await body();
        done.complete();
      } catch (error, stack) {
        done.completeError(error, stack);
      }
    },
    onUncaught,
    zoneSpecification: zone,
  );
  return done.future;
}

/// Runs [body] and returns the errors nobody handled, for a test that expects
/// some.
Future<List<Object>> crashesFrom(
  WidgetTester tester,
  Future<void> Function() body,
) async {
  final crashes = <Object>[];
  await catchingUncaught(body, (error, _) => crashes.add(error));
  if (tester.takeException() case final Object crash) crashes.add(crash);
  return crashes;
}

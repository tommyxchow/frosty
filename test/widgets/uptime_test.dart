import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/services/shared_timer_service.dart';
import 'package:frosty/widgets/uptime.dart';
import 'package:material_ui/material_ui.dart';

import '../support/cases.dart';

void main() {
  final clock = SharedTimerService.instance;

  /// The clock is set right when the first time shows, so a start is worked out
  /// from a clock that already runs.
  void keepRunning() {
    void onTick() {}
    clock.addListener(onTick);
    addTearDown(() => clock.removeListener(onTick));
  }

  runWidgetCases('channel/uptime', (tester, c) async {
    keepRunning();
    // The app reads the real clock, so the case is moved to the present.
    final age = DateTime.parse(
      c.given['now'],
    ).difference(DateTime.parse(c.given['started']));
    await tester.pumpWidget(_app([_startedAgo(clock, age)]));
    expect(find.text(c.then['shown']), findsOneWidget);
  });

  // Each start is a hair short of an hour ago, so any time passing at all
  // turns 0:59:59 into 1:00:00. A slow machine may already be some seconds on.
  const almostAnHour = Duration(hours: 1, microseconds: -1);

  testWidgets('the time moves on every second, for every stream at once', (
    tester,
  ) async {
    keepRunning();
    await tester.pumpWidget(
      _app([
        _startedAgo(clock, almostAnHour),
        _startedAgo(clock, almostAnHour + const Duration(hours: 1)),
      ]),
    );
    await tester.pump(const Duration(milliseconds: 999));
    expect(find.text('0:59:59'), findsOneWidget);
    expect(find.text('1:59:59'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1));
    expect(_shown('1:00'), findsOneWidget);
    expect(_shown('2:00'), findsOneWidget);
  });

  testWidgets('one stream leaving does not stop the clock of another', (
    tester,
  ) async {
    keepRunning();
    final staying = _startedAgo(clock, almostAnHour);
    await tester.pumpWidget(_app([staying, _startedAgo(clock, almostAnHour)]));
    await tester.pumpWidget(_app([staying]));
    expect(find.text('0:59:59'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(_shown('1:00'), findsOneWidget);
  });

  testWidgets('after a while with no time on screen, the right time shows '
      'straight away', (tester) async {
    await tester.pumpWidget(_app([_startedAgo(clock, Duration.zero)]));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(_app([]));

    final started = clock.currentTime.subtract(almostAnHour);
    expect(DateTime.now().difference(started).inHours, 1);
    await tester.pumpWidget(_app([_startedAgo(clock, almostAnHour)]));
    expect(_shown('1:00'), findsOneWidget);
  });
}

Uptime _startedAgo(SharedTimerService clock, Duration age) => Uptime(
  startTime: clock.currentTime.subtract(age).toUtc().toIso8601String(),
);

/// A time live with these hours and minutes.
Finder _shown(String hours) => find.textContaining(RegExp('^$hours:\\d\\d\$'));

Widget _app(List<Uptime> times) => MaterialApp(home: Column(children: times));

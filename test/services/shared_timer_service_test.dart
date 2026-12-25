import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/services/shared_timer_service.dart';

import '../support/cases.dart';
import '../support/fake_async.dart';

void main() {
  final clock = SharedTimerService.instance;

  runCases('player-web/uptime-clock', (c) {
    fakeAsync((time) {
      final updates = <String, int>{};
      final shown = <String, void Function()>{};

      for (final step in c.when) {
        switch (step) {
          case {'shows': final String card}:
            updates[card] = 0;
            void onTick() => updates[card] = updates[card]! + 1;
            shown[card] = onTick;
            clock.addListener(onTick);
          case {'hides': final String card}:
            clock.removeListener(shown.remove(card)!);
          case {'after': final num seconds}:
            time.elapse(Duration(milliseconds: (seconds * 1000).round()));
          case _:
            throw ArgumentError('No step called "$step"');
        }
      }

      expect({
        'updates': updates,
        'running': time.periodicTimerCount == 1,
      }, c.then);
      expect(time.periodicTimerCount, lessThanOrEqualTo(1));

      shown.values.forEach(clock.removeListener);
      expect(time.pendingTimers, isEmpty);
    });
  });

  // These two compare with the real time, which nobody can put in a case.
  test('each update carries the time it happened', () {
    fakeAsync((time) {
      void onTick() {}
      clock.addListener(onTick);
      final before = DateTime.now();
      time.elapse(const Duration(seconds: 1));

      expect(clock.currentTime.isBefore(before), isFalse);
      expect(clock.currentTime.isAfter(DateTime.now()), isFalse);
      clock.removeListener(onTick);
    });
  });

  test('a card shown after a while without any starts on the old time', () {
    // Bug, pinned as is: the time should be fresh when the first card shows.
    // Its uptime is behind by as long as no card was on screen, and jumps
    // after a second.
    fakeAsync((time) {
      void onTick() {}
      clock.addListener(onTick);
      time.elapse(const Duration(seconds: 1));
      final lastUpdate = clock.currentTime;
      clock.removeListener(onTick);

      clock.addListener(onTick);
      expect(clock.currentTime, lastUpdate);
      clock.removeListener(onTick);
    });
  });
}

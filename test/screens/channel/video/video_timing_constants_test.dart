import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/video/video_timing_constants.dart';

/// The waits themselves are pinned by the shared cases in `test/cases/player/`.
/// This holds the one rule those can't explain: three layers watch for a
/// stall, and two of them are native code that Dart can't see.
void main() {
  test('the app deals with a stall after the iPhone player and before the '
      'Android one', () {
    const iPhonePlayer = Duration(seconds: 1);
    // STALL_WATCHDOG_MS in the plugin's VideoPlayerObserver.kt.
    const androidPlayer = Duration(seconds: 12);

    expect(
      VideoTimingConstants.stallDetectionDelay,
      allOf(greaterThan(iPhonePlayer), lessThan(androidPlayer)),
      reason:
          'The iPhone player gets the first try. On Android the app has to '
          'jump to live before the player tears itself down and starts over.',
    );
  });
}

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Turns the phone dark and light again, and checks that its clock and battery
/// can be read over the open page. The iPhone only looks at how bright the page
/// is, Android at the icons.
Future<void> expectReadableStatusBar(WidgetTester tester) async {
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  for (final brightness in [Brightness.dark, Brightness.light]) {
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    final style = SystemChrome.latestStyle!;
    expect(style.statusBarBrightness, brightness);
    expect(style.statusBarIconBrightness, isNot(brightness));
  }
}

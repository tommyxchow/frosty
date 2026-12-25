import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // Android closes and reopens the app for every change that isn't listed, and
  // the stream is gone. No test can plug in a keyboard, and copying Flutter's
  // template over this file would take the last two out again.
  test('a keyboard or a mouse that connects does not restart the app', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final handled = RegExp(
      'android:configChanges="([^"]*)"',
    ).firstMatch(manifest)![1]!.split('|');
    expect(
      handled,
      containsAll(['keyboard', 'keyboardHidden', 'navigation', 'touchscreen']),
    );
  });
}

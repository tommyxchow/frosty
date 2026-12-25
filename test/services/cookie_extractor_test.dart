import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/services/cookie_extractor.dart';

import '../support/fake_phone.dart';

/// The phone's side is Swift and Kotlin in this repo, so the names here are
/// the ones it listens for.
void main() {
  late List<MethodCall> calls;
  Object? Function() cookie = () => null;

  setUp(() {
    calls = [];
    answerChannel(const MethodChannel('frosty/cookie_extractor'), (call) {
      calls.add(call);
      return cookie();
    });
  });

  test("Twitch's web sign-in is asked of the phone and passed on", () async {
    cookie = () => 'FAKE-TOKEN';
    expect(await CookieExtractor.extractTwitchAuthToken(), 'FAKE-TOKEN');
    expect(calls.single.method, 'extractTwitchAuthToken');
    expect(calls.single.arguments, isNull);
  });

  test('nobody signed in on the web is nothing, not an error', () async {
    cookie = () => null;
    expect(await CookieExtractor.extractTwitchAuthToken(), isNull);
  });

  test('a phone that fails to look says so', () {
    cookie = () => throw PlatformException(code: 'FAKE-COOKIE-FAILURE');
    expect(
      CookieExtractor.extractTwitchAuthToken(),
      throwsA(isA<PlatformException>()),
    );
  });
}

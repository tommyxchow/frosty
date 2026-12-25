import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/utils/twitch_oauth_scopes.dart';

import '../../scripts/get_twitch_token.dart';

void main() {
  group('authorizeUrl', () {
    test("asks for a token with the same rights as the app's login", () {
      final url = authorizeUrl('abc');

      expect(url.origin + url.path, 'https://id.twitch.tv/oauth2/authorize');
      expect(url.queryParameters, {
        'client_id': 'abc',
        'redirect_uri': redirectUri,
        'response_type': 'token',
        'scope': twitchSignInScopes().join(' '),
        'force_verify': 'true',
      });
    });
  });

  group('openCommand', () {
    const url = 'https://example.com/?a=1&b=2&c=3';

    test('passes the whole address on every system', () {
      for (final os in ['windows', 'macos', 'linux']) {
        expect(openCommand(os, url).$2.last, url, reason: os);
      }
    });

    test('does not go through a shell on Windows, which stops at the &', () {
      expect(openCommand('windows', url).$1, isNot(contains('cmd')));
    });
  });

  group('tokenFromAddress', () {
    test('reads the token from the address Twitch returns to', () {
      expect(
        tokenFromAddress(
          ' https://www.twitch.tv/login#access_token=abc123&scope=chat%3Aread'
          '&token_type=bearer ',
        ),
        'abc123',
      );
    });

    test('reads it from an address that was cut off or picked up extras', () {
      for (final address in [
        'https://www.twitch.tv/login#access_token=abc123&scope=chat%3',
        'https://www.twitch.tv/login#scope=chat%3Aread&access_token=abc123',
        'https://www.twitch.tv/login#access_token=abc123\x1b[201~',
      ]) {
        expect(tokenFromAddress(address), 'abc123', reason: address);
      }
    });

    test('is null without a token', () {
      for (final address in [
        '',
        'https://www.twitch.tv/?no-reload=true',
        'https://www.twitch.tv/login#access_token=',
        'https://twitch.tv/login?error=access_denied',
      ]) {
        expect(tokenFromAddress(address), isNull, reason: address);
      }
    });
  });

  group('parseTokenInfo', () {
    final now = DateTime(2026, 12, 24);
    final answer = {
      'client_id': 'abc',
      'login': 'frosty_test',
      'user_id': '1',
      'expires_in': const Duration(days: 60).inSeconds,
    };

    test('reads whose token it is and when it ends', () {
      final info = parseTokenInfo(
        jsonEncode(answer),
        clientId: 'abc',
        now: now,
      );

      expect(info.login, 'frosty_test');
      expect(info.expires, now.add(const Duration(days: 60)));
    });

    test("refuses another app's token", () {
      expect(
        () => parseTokenInfo(jsonEncode(answer), clientId: 'other', now: now),
        throwsFormatException,
      );
    });

    test('refuses a token that belongs to no account', () {
      final appToken = {...answer, 'login': null};
      expect(
        () => parseTokenInfo(jsonEncode(appToken), clientId: 'abc', now: now),
        throwsFormatException,
      );
    });
  });
}

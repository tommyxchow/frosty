/// Where a build finds Twitch, and that nobody can move that for a store build.
///
/// The addresses are fixed when the app is built, so each check here builds
/// them again with the settings it is about.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The addresses in a build with these settings.
Future<List<String>> _addressesOf(Map<String, String> settings) async {
  final flutter = Platform.environment['FLUTTER_ROOT']!;
  final result = await Process.run('$flutter/bin/cache/dart-sdk/bin/dart', [
    for (final MapEntry(:key, :value) in settings.entries) '-D$key=$value',
    'test/support/print_addresses.dart',
  ]);
  expect(result.exitCode, 0, reason: '${result.stderr}');
  return (jsonDecode('${result.stdout}') as List).cast<String>();
}

const _real = [
  'https://api.twitch.tv/helix',
  'https://id.twitch.tv/oauth2',
  'https://gql.twitch.tv',
  'wss://irc-ws.chat.twitch.tv:443',
  'https://usher.ttvnw.net/api/v2/channel/hls',
  'https://player.twitch.tv/',
  'https://twitch.tv/login',
  'https://www.twitch.tv/?no-reload=true',
  'https://static-cdn.jtvnw.net/emoticons/v2',
  'https://static-cdn.jtvnw.net/badges/v1',
  'https://recent-messages.robotty.de/api/v2',
  'https://api.betterttv.net/3/cached',
  'https://cdn.betterttv.net/emote',
  'https://api.frankerfacez.com/v1',
  'https://7tv.io/v3',
  'wss://events.7tv.io/v3',
  'https:',
];

const _testServer = {'TEST_SERVER': '10.0.2.2:4000'};

void main() {
  test('a build that names no test server asks the real Twitch', () async {
    expect(await _addressesOf({}), _real);
  });

  test(
    'a test build asks the server it was built for, and only that',
    () async {
      final addresses = await _addressesOf(_testServer);

      expect(addresses.first, 'http://10.0.2.2:4000/api.twitch.tv/helix');
      expect(addresses[3], 'ws://10.0.2.2:4000/irc-ws.chat.twitch.tv:443');
      expect(addresses.last, 'http:');
      expect(
        addresses.take(addresses.length - 1),
        everyElement(matches(r'^(http|ws)://10\.0\.2\.2:4000/')),
      );
    },
  );

  // Flutter sets these itself, in every build that people get.
  for (final kind in ['dart.vm.product', 'dart.vm.profile']) {
    test("a store build can't be sent to a test server ($kind)", () async {
      expect(await _addressesOf({..._testServer, kind: 'true'}), _real);
    });
  }

  test('nothing else in the app has an address of its own', () {
    // Pages a person opens, and what the video says it comes from.
    const links = {
      r'https://7tv.app/emotes/$id',
      r'https://betterttv.com/emotes/$id',
      r'https://github.com/tommyxchow/frosty',
      r'https://github.com/tommyxchow/frosty/releases/tag/v$version',
      r'https://player.twitch.tv',
      r'https://recent-messages.robotty.de/',
      r'https://tommychow.com',
      r'https://www.buymeacoffee.com/tommychow',
      r'https://www.frankerfacez.com/emoticon/$id',
      r'https://www.twitch.tv/$userLogin/report',
    };
    final address = RegExp(r'''(?:https?|wss?)://\w[^'"]*|host: ['"][^'"]*''');
    final found = <String>{
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            !file.path.endsWith('addresses.dart'))
          for (final line in file.readAsLinesSync())
            if (!line.trimLeft().startsWith('//'))
              for (final match in address.allMatches(line)) match[0]!,
    };

    expect(
      found.difference(links),
      isEmpty,
      reason:
          'An address the app talks to belongs in lib/addresses.dart, or a '
          'test build would still ask the real one.',
    );
  });
}

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/playback_access_token.dart';

import '../support/cases.dart';

void main() {
  runCases('records/stream-tokens', (c) {
    final token = PlaybackAccessToken.fromGqlResponse({
      'data': {
        'streamPlaybackAccessToken': {
          'value': c.given['token'],
          'signature': 'FAKE-SIGNATURE',
        },
      },
    });
    // The player sends both back exactly as they came.
    expect(token.value, c.given['token']);
    expect(token.signature, 'FAKE-SIGNATURE');
    expect({
      'hidesAds': token.hideAds,
      'subscriberOnlyQualities': token.restrictedQualities,
    }, c.then);
  });

  test('a token that can\'t be read leaves nothing of itself in the log', () {
    final lines = <String?>[];
    final print = debugPrint;
    debugPrint = (line, {wrapWidth}) => lines.add(line);
    addTearDown(() => debugPrint = print);

    PlaybackAccessToken.fromGqlResponse({
      'data': {
        'streamPlaybackAccessToken': {
          'value': '{"viewer": "FAKE-VIEWER", ',
          'signature': 'FAKE-SIGNATURE',
        },
      },
    });
    expect(lines.single, isNot(contains('FAKE')));
  });
}

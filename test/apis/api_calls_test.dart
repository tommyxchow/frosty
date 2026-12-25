import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/apis/twitch_gql_api.dart';
import 'package:frosty/models/playback_access_token.dart';

import '../support/cases.dart';
import '../support/records.dart';
import 'api_cases.dart';

void main() {
  runApiCases('api/streams_and_categories');
  runApiCases('api/people');
  runApiCases('api/signing_in');
  runApiCases('api/chat');
  runApiCases('api/moderating');
  runApiCases('api/emote_services');
  runApiCases('api/playback_token');
  runApiCases('api/errors');

  runCases('api/playback_address', (c) {
    final gql = TwitchGqlApi(Dio());
    final Json given = c.given;
    Uri address() => Uri.parse(
      gql.buildHlsUrl(
        login: given['login'],
        token: PlaybackAccessToken(
          value: given['token'],
          signature: given['signature'],
        ),
      ),
    );

    final first = address();
    final session = first.queryParameters['play_session_id'];
    expect(session, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(int.parse(first.queryParameters['p']!), inInclusiveRange(0, 999998));
    expect({
      'url': '$first'.split('?').first,
      'query': {
        ...first.queryParameters,
        'play_session_id': '{32 random hex digits}',
        'p': '{a random number below 999999}',
      },
      'playerHeaders': TwitchGqlApi.playbackHttpHeaders,
    }, c.then);

    // Twitch tells two viewers apart by this.
    expect(address().queryParameters['play_session_id'], isNot(session));
  });

  runCases('api/who_gets_which_token', (c) async {
    final outcome = await play(_answeredWithNothing(c));

    final [request] = outcome.sent;
    expect({
      'url': '${request.uri}',
      'token': request.headers['Authorization'],
    }, c.then);
  });

  runCases('api/every_request', (c) async {
    final outcome = await play(_answeredWithNothing(c));

    final [RequestOptions request] = outcome.sent;
    expect({
      'headers': {
        for (final MapEntry(:key, :value) in request.headers.entries)
          key.toLowerCase(): value,
      },
      'secondsToConnect': request.connectTimeout?.inSeconds,
      'secondsToSend': request.sendTimeout?.inSeconds,
      'secondsToReply': request.receiveTimeout?.inSeconds,
      'redirects': request.followRedirects ? request.maxRedirects : 0,
    }, fillIn(c.then));
  });

  group('every call the app can make', () {
    final cases = loadCases('api/when_a_call_fails');
    final failures = loadCases('api/errors');

    // A new call without a line there would go untested.
    test('has a case for when it fails', () {
      expect({
        for (final c in cases) (c.given as Json)['call'],
      }, calls.keys.toSet());
    });

    runCases('api/when_a_call_fails', (c) async {
      final then = c.then as Json;
      final exceptions = then['except'] as Json? ?? const {};
      expect({
        for (final failure in failures) failure.name,
      }, containsAll(exceptions.keys));

      for (final failure in failures) {
        final Json given = failure.given;
        final [Json answer] = given['servers'] as List;
        final expected = exceptions[failure.name] ?? then['everyFailure'];

        final outcome = await play({
          ...c.given as Json,
          'servers': [answer],
        });

        final Json passedOn = {...(failure.then as Json)['error'] as Json};
        if (then['saysWho'] case final String who) {
          passedOn['message'] = (passedOn['message'] as String).replaceFirst(
            'Twitch',
            who,
          );
        }

        expect(outcome.sent, hasLength(1), reason: failure.name);
        expect(outcome.ending, switch (expected) {
          Map() => expected,
          'is passed on' => {'error': passedOn},
          _ => throw ArgumentError('No test knows "$expected"'),
        }, reason: failure.name);
        expect(
          outcome.crashReports,
          hasLength((failure.then as Json).containsKey('crashReports') ? 1 : 0),
          reason: failure.name,
        );
      }
    });
  });
}

/// The answer doesn't matter to a case about the request.
Json _answeredWithNothing(Case c) => {
  ...c.given as Json,
  'servers': [
    {'fails': 'no network'},
  ],
};

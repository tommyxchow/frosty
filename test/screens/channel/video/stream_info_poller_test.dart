import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/screens/channel/video/stream_info_poller.dart';

import '../../../support/cases.dart';
import '../../../support/fake_http.dart';
import '../../../support/records.dart';

/// `given` is what Twitch answers, one after another. `then` is what each
/// question got back, and what was asked of Twitch.
void main() {
  runWidgetCases('player-web/stream-info', (tester, c) async {
    final http = await fakeHttp();
    final answers = [...(c.given as List).cast<String>()];
    final requests = <String>[];
    // Answers in order, which the fake server can't, since it knows one answer
    // per address.
    http.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          final url = Uri.parse('${request.uri}');
          final asksStream = switch ('$url') {
            'https://api.twitch.tv/helix/streams?user_login=mapletree' => true,
            'https://api.twitch.tv/helix/channels?broadcaster_id=2002' => false,
            _ => throw ArgumentError('Nobody should ask $url'),
          };
          requests.add(asksStream ? 'stream' : 'channel');
          final answer = answers.isEmpty ? 'live' : answers.removeAt(0);
          if (answer == 'unreachable') {
            return handler.reject(
              DioException.connectionError(
                requestOptions: request,
                reason: 'FAKE-DEAD-NETWORK',
              ),
            );
          }
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 200,
              data: reply([
                if (!asksStream)
                  channelJson(id: '2002', name: 'MapleTree')
                else if (answer == 'live')
                  streamJson(userId: '2002', name: 'MapleTree'),
              ]),
            ),
          );
        },
      ),
    );
    final poller = StreamInfoPoller(
      twitchApi: TwitchApi(http.dio),
      userLogin: 'mapletree',
      userId: '2002',
      now: tester.binding.clock.now,
    );

    final results = <String, String>{};
    void ask(String name, {bool atOnce = false}) {
      results[name] = 'waiting';
      unawaited(
        poller.fetch(forceUpdate: atOnce).then((result) {
          results[name] = switch (result) {
            null => 'skipped',
            StreamInfoResult(stream: final stream?) => _known(
              'live',
              stream.userName,
            ),
            StreamInfoResult(offlineChannel: final channel?) => _known(
              'offline',
              channel.broadcasterName,
            ),
            _ => 'unknown',
          };
        }),
      );
    }

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(Duration.zero);
      }
    }

    for (final step in c.when) {
      switch (step) {
        case {'ask': final String name}:
          ask(name);
        case {'ask at once': final String name}:
          ask(name, atOnce: true);
        case {'after': final num seconds}:
          await tester.pump(Duration(milliseconds: (seconds * 1000).round()));
        case _:
          throw ArgumentError('No step called "$step"');
      }
      await settle();
    }

    expect({...results, 'requests': requests}, c.then);
    // A case may end while a second look is still due.
    await tester.pump(const Duration(seconds: 2));
    await settle();
  });
}

/// [state], as long as it is about the right channel.
String _known(String state, String channel) =>
    channel == 'MapleTree' ? state : '$state, but it is $channel';

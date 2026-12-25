import 'package:flutter_test/flutter_test.dart';

import '../../../support/cases.dart';
import '../../../support/records.dart';
import '../../../support/test_app.dart';
import 'web_player.dart';

/// Opens the player a case starts from. `test/cases/player-web/README.md` says
/// what each word means.
Future<void> runPlayerCase(WidgetTester tester, Case c) async {
  final given = c.given as Json;
  await withApp(
    tester,
    settings: given['settings'] as Json? ?? const {},
    preferences: {
      for (final MapEntry(key: channel, :value)
          in (given['last quality'] as Json? ?? const {}).entries)
        'last_stream_quality_$channel': value as Object,
    },
    (app) async {
      if (given['chat delay left over'] case final num delay) {
        app.settings.syncedChatDelay = delay.toDouble();
      }
      final player = await WebPlayer.open(
        app,
        phone: given['phone'] as String?,
        twitch: given['twitch'] as String? ?? 'live',
        hasPip: given['has picture-in-picture'] as bool? ?? true,
        autoPip: given['shrinks by itself'] as bool? ?? true,
      );
      switch (given['so far']) {
        case 'the channel is opening':
          break;
        case 'the page has loaded':
          await player.load();
        case null:
          await player.load();
          await player.step({'page says': 'the video is playing'});
          player.forgetSoFar();
        case final other:
          throw ArgumentError('No start called "$other"');
      }
      for (final step in c.when) {
        await player.step(step as Json);
      }
      player.check(c.then as Json);
    },
  );
}

void main() {
  runWidgetCases('player-web/opening', runPlayerCase);
  runWidgetCases('player-web/controls', runPlayerCase);
  runWidgetCases('player-web/playback', runPlayerCase);
  runWidgetCases('player-web/quality', runPlayerCase);
  runWidgetCases('player-web/latency', runPlayerCase);
  runWidgetCases('player-web/settings-while-watching', runPlayerCase);
  runWidgetCases('player-web/stream-checks', runPlayerCase);
  runWidgetCases('player-web/picture-in-picture', runPlayerCase);
  runWidgetCases('player-web/closing', runPlayerCase);
}

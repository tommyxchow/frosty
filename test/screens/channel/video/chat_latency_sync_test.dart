import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/video/chat_latency_sync.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';

import '../../../support/cases.dart';

void main() {
  runCases('player-web/chat-delay', (c) {
    final settings = SettingsStore.fromJson({
      'autoSyncChatDelay': c.given['following'],
    })..syncedChatDelay = (c.given['delay'] as num).toDouble();
    final sync = ChatLatencySync(settingsStore: settings);

    for (final step in c.when) {
      switch (step) {
        case {'reading': final num seconds}:
          sync.report(seconds.toDouble());
        case {'start over': true}:
          sync.reset();
        case _:
          throw ArgumentError('No step called "$step"');
      }
    }

    expect(settings.syncedChatDelay, c.then);
  });
}

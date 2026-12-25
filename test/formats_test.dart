import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/irc.dart';
import 'package:frosty/models/stream.dart';
import 'package:frosty/screens/channel/chat/stores/chat_assets_store.dart';
import 'package:frosty/screens/home/stream_list/stream_card.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:material_ui/material_ui.dart';

import 'support/cases.dart';
import 'support/records.dart';
import 'support/test_app.dart';

void main() {
  runWidgetCases('format/chat_times', (tester, c) async {
    await withApp(tester, (app) async {
      tester.platformDispatcher.localesTestValue = [
        Locale(c.given['phoneLanguage']),
      ];
      final sentAt = DateTime.parse(c.given['sentAt']);
      final message = IRCMessage.fromString(
        chatLine(
          'Hello',
          tags: {'tmi-sent-ts': '${sentAt.millisecondsSinceEpoch}'},
        ),
      );
      await app.show(
        Scaffold(
          body: Builder(
            builder: (context) => Text.rich(
              TextSpan(
                children: message.generateSpan(
                  context,
                  assetsStore: ChatAssetsStore(
                    twitchApi: app.twitchApi,
                    bttvApi: app.bttvApi,
                    ffzApi: app.ffzApi,
                    sevenTVApi: app.sevenTVApi,
                    globalAssetsStore: app.globalAssets,
                  ),
                  badgeScale: 1,
                  emoteScale: 1,
                  launchExternal: false,
                  timestamp: switch (c.given['clock']) {
                    'off' => TimestampType.disabled,
                    '12-hour' => TimestampType.twelve,
                    '24-hour' => TimestampType.twentyFour,
                    final other => throw ArgumentError(other),
                  },
                ),
              ),
            ),
          ),
        ),
      );
      final line = tester.widget<RichText>(find.byType(RichText));
      final shown = c.then['shown'];
      expect(
        line.text.toPlainText(),
        '${shown == null ? '' : '$shown '}Rowan: Hello',
      );
    });
  });

  runWidgetCases('format/viewer_counts', (tester, c) async {
    await withApp(tester, (app) async {
      tester.platformDispatcher.localesTestValue = [
        Locale(c.given['phoneLanguage']),
      ];
      app.http.mock.onGet(
        'https://api.twitch.tv/helix/users',
        (server) => server.reply(200, reply([userJson()])),
      );
      await app.show(
        Scaffold(
          body: StreamCard(
            streamInfo: StreamTwitch.fromJson(
              streamJson(viewers: c.given['viewers']),
            ),
            showThumbnail: false,
          ),
        ),
      );
      expect(find.text(c.then['shown']), findsOneWidget);
    });
  });
}

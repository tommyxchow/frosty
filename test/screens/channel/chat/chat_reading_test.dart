import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/irc.dart';
import 'package:frosty/screens/channel/chat/stores/chat_tabs_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/test_app.dart';
import 'chat_script.dart';

void main() {
  runChatCases('chat/reading');
  runChatCases('chat/kept_messages');
  runChatCases('chat/holding');
  runChatCases('chat/removed_messages');
  runChatCases('chat/opening_deleted');
  runChatCases('chat/bans');
  runChatCases('chat/muted_words');
  runChatCases('chat/blocked_people');

  testWidgets('a chat left while scrolled up gets the unread dot', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final tabs =
          ChatTabsStore(
            twitchApi: app.twitchApi,
            bttvApi: app.bttvApi,
            ffzApi: app.ffzApi,
            sevenTVApi: app.sevenTVApi,
            authStore: app.auth,
            settingsStore: app.settings,
            globalAssetsStore: app.globalAssets,
            primaryChannelId: '2002',
            primaryChannelLogin: 'mapletree',
            primaryDisplayName: 'MapleTree',
          )..addTab(
            channelId: '2003',
            channelLogin: 'birchtree',
            displayName: 'BirchTree',
          );
      app.onClose(tabs.dispose);
      tabs.setActiveTab(1);
      final birch = tabs.tabs[1].chatStore!;
      await app.show(
        ListView(
          reverse: true,
          controller: birch.scrollController,
          children: const [SizedBox(height: 5000)],
        ),
      );
      birch.scrollController.jumpTo(500);
      tabs.setActiveTab(0);
      expect(tabs.hasUnreadMessages(1), isFalse);

      birch.messageBuffer.add(IRCMessage.createNotice(message: 'A notice'));
      expect(tabs.hasUnreadMessages(1), isFalse);

      birch.messageBuffer.add(
        IRCMessage.fromString(
          '@display-name=Rowan;id=m1;user-id=1001 '
          ':rowan!rowan@rowan.tmi.twitch.tv PRIVMSG #birchtree :Hi',
        ),
      );
      expect(tabs.hasUnreadMessages(1), isTrue);
    });
  });
}

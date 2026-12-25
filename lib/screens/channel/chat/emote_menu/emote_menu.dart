import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/models/emotes.dart';
import 'package:frosty/screens/channel/chat/emote_menu/emote_menu_panel.dart';
import 'package:frosty/screens/channel/chat/emote_menu/recent_emotes_panel.dart';
import 'package:frosty/screens/channel/chat/stores/chat_store.dart';
import 'package:frosty/widgets/frosty_page_view.dart';
import 'package:material_ui/material_ui.dart';

/// The pages of emotes under the text field. It is made anew each time the menu
/// opens.
class EmoteMenu extends StatefulWidget {
  final ChatStore chatStore;

  const EmoteMenu({super.key, required this.chatStore});

  @override
  State<EmoteMenu> createState() => _EmoteMenuState();
}

class _EmoteMenuState extends State<EmoteMenu> {
  List<Emote> _recentEmotes = const [];

  /// The recent emotes in the order they had when this menu first showed them.
  /// Every pick moves one to the front, and doing that here would slide another
  /// emote under the finger. The new order shows when the menu opens again.
  List<Emote> _recentEmotesInPlace() {
    final latest = widget.chatStore.assetsStore.recentEmotes;
    // An empty list has nothing that could move, and clearing it shows at once.
    if (_recentEmotes.isEmpty || latest.isEmpty) _recentEmotes = [...latest];
    return _recentEmotes;
  }

  @override
  Widget build(BuildContext context) {
    final chatStore = widget.chatStore;

    return Observer(
      builder: (context) => FrostyPageView(
        headers: [
          'Recent',
          if (chatStore.settings.showTwitchEmotes) 'Twitch',
          if (chatStore.settings.show7TVEmotes) '7TV',
          if (chatStore.settings.showBTTVEmotes) 'BTTV',
          if (chatStore.settings.showFFZEmotes) 'FFZ',
        ],
        tabActions: {
          if (chatStore.assetsStore.recentEmotes.isNotEmpty)
            0: IconButton(
              onPressed: () {
                chatStore.assetsStore.recentEmotes.clear();
                chatStore.updateNotification('Recent emotes cleared');
              },
              icon: const Icon(Icons.delete_outline_rounded),
              tooltip: 'Clear recent emotes',
              iconSize: 20,
            ),
        },
        children: [
          RecentEmotesPanel(chatStore: chatStore, emotes: _recentEmotesInPlace),
          if (chatStore.settings.showTwitchEmotes)
            EmoteMenuPanel(
              chatStore: chatStore,
              twitchEmotes: chatStore.assetsStore.userEmoteSectionToEmotes,
            ),
          ...[
            if (chatStore.settings.show7TVEmotes)
              chatStore.assetsStore.sevenTVEmotes,
            if (chatStore.settings.showBTTVEmotes)
              chatStore.assetsStore.bttvEmotes,
            if (chatStore.settings.showFFZEmotes)
              chatStore.assetsStore.ffzEmotes,
          ].map(
            (emotes) => EmoteMenuPanel(chatStore: chatStore, emotes: emotes),
          ),
        ],
      ),
    );
  }
}

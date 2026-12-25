import 'package:frosty/models/emotes.dart';
import 'package:frosty/screens/channel/chat/emote_menu/emote_menu_section.dart';
import 'package:frosty/screens/channel/chat/stores/chat_store.dart';
import 'package:frosty/widgets/frosty_page_view.dart';
import 'package:material_ui/material_ui.dart';

/// The emotes of a service other than Twitch: the channel's and everyone's.
class EmoteMenuPanel extends StatelessWidget {
  final ChatStore chatStore;
  final List<Emote> emotes;

  const EmoteMenuPanel({
    super.key,
    required this.chatStore,
    required this.emotes,
  });

  @override
  Widget build(BuildContext context) {
    final globalEmotes = emotes
        .where(
          (emote) =>
              emote.type == EmoteType.bttvGlobal ||
              emote.type == EmoteType.ffzGlobal ||
              emote.type == EmoteType.sevenTVGlobal,
        )
        .toList();

    final channelEmotes = emotes
        .where(
          (emote) =>
              emote.type == EmoteType.bttvChannel ||
              emote.type == EmoteType.bttvShared ||
              emote.type == EmoteType.ffzChannel ||
              emote.type == EmoteType.sevenTVChannel,
        )
        .toList();

    return FrostyPageView(
      headers: [if (channelEmotes.isNotEmpty) 'Channel', 'Global'],
      children: [
        if (channelEmotes.isNotEmpty)
          EmoteMenuSection(chatStore: chatStore, emotes: channelEmotes),
        EmoteMenuSection(chatStore: chatStore, emotes: globalEmotes),
      ],
    );
  }
}

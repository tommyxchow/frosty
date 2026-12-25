import 'package:collection/collection.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/models/emotes.dart';
import 'package:frosty/screens/channel/chat/emote_menu/emote_menu_section.dart';
import 'package:frosty/screens/channel/chat/stores/chat_store.dart';
import 'package:frosty/utils/twitch_oauth_scopes.dart';
import 'package:frosty/widgets/frosty_page_view.dart';
import 'package:frosty/widgets/permission_offer.dart';
import 'package:material_ui/material_ui.dart';

/// Twitch's emotes, with a page for the open channel, for each channel the user
/// subscribes to, and for what everyone has or they unlocked.
class TwitchEmotesPanel extends StatelessWidget {
  final ChatStore chatStore;

  const TwitchEmotesPanel({super.key, required this.chatStore});

  @override
  Widget build(BuildContext context) {
    return Observer(
      builder: (context) {
        final assets = chatStore.assetsStore;
        final sections = assets.userEmoteSectionToEmotes;
        // A subscriber can use everything the channel has.
        final usable = chatStore.userState.subscriber
            ? null
            : assets.userEmoteUrls;

        return FrostyPageView(
          headers: [for (final title in sections.keys) title.split(' ')[0]],
          children: [
            for (final emotes in sections.values)
              EmoteMenuSection(
                chatStore: chatStore,
                emotes: usable == null ? emotes : _usableFirst(emotes, usable),
                usable: usable,
                header: const PermissionOffer(
                  feature: TwitchFeature.everyEmote,
                  message: 'Log in again to see all your emotes.',
                ),
              ),
          ],
        );
      },
    );
  }

  /// Someone who doesn't subscribe can use a few of the channel's many, like
  /// those for following it.
  List<Emote> _usableFirst(List<Emote> emotes, Set<String> usable) {
    bool isUsable(Emote emote) => usable.contains(emote.url);
    return [...emotes.where(isUsable), ...emotes.whereNot(isUsable)];
  }
}

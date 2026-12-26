import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/constants.dart';
import 'package:frosty/models/emotes.dart';
import 'package:frosty/models/irc.dart';
import 'package:frosty/screens/channel/chat/stores/chat_store.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:frosty/utils/context_extensions.dart';
import 'package:frosty/widgets/alert_message.dart';
import 'package:frosty/widgets/frosty_cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class RecentEmotesPanel extends StatelessWidget {
  final ChatStore chatStore;

  /// Gives the emotes to show, in order.
  final List<Emote> Function() emotes;

  const RecentEmotesPanel({
    super.key,
    required this.chatStore,
    required this.emotes,
  });

  @override
  Widget build(BuildContext context) {
    return Observer(
      builder: (context) {
        final recentEmotes = emotes();
        if (recentEmotes.isEmpty) {
          return const Center(
            child: AlertMessage(message: 'No recent emotes'),
          );
        }

        final validEmotes = [
          ...chatStore.assetsStore.emoteToObject.values,
          ...chatStore.assetsStore.userEmoteToObject.values,
        ];

        return MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: GridView.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: context.isPortrait
                  ? 8
                  : context.read<SettingsStore>().showVideo
                  ? 6
                  : 16,
            ),
            itemBuilder: (context, index) {
              final emote = recentEmotes[index];
              final matchingEmotes = validEmotes.where(
                (existingEmote) =>
                    existingEmote.name == emote.name &&
                    existingEmote.type == emote.type,
              );

              return InkWell(
                onTap: matchingEmotes.isNotEmpty
                    ? () => chatStore.addEmote(emote)
                    : null,
                onLongPress: () {
                  HapticFeedback.lightImpact();

                  IRCMessage.showEmoteDetailsBottomSheet(
                    context,
                    emote: emote,
                    launchExternal: chatStore.settings.launchUrlExternal,
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Center(
                    child: Semantics(
                      label: emote.name,
                      child: FrostyCachedNetworkImage(
                        imageUrl: matchingEmotes.isNotEmpty
                            ? matchingEmotes.first.url
                            : emote.url,
                        color: matchingEmotes.isNotEmpty
                            ? null
                            : const Color.fromRGBO(255, 255, 255, 0.5),
                        colorBlendMode: matchingEmotes.isNotEmpty
                            ? null
                            : BlendMode.modulate,
                        height:
                            emote.height?.toDouble() ?? defaultEmoteSize,
                        width: emote.width?.toDouble(),
                      ),
                    ),
                  ),
                ),
              );
            },
            itemCount: recentEmotes.length,
          ),
        );
      },
    );
  }
}

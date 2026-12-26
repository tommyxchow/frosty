import 'package:flutter/services.dart';
import 'package:frosty/constants.dart';
import 'package:frosty/models/emotes.dart';
import 'package:frosty/models/irc.dart';
import 'package:frosty/screens/channel/chat/stores/chat_store.dart';
import 'package:frosty/utils/context_extensions.dart';
import 'package:frosty/widgets/frosty_cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

class EmoteMenuSection extends StatefulWidget {
  final ChatStore chatStore;
  final List<Emote> emotes;

  /// The pictures of the emotes that can be written. The others can only be
  /// looked at. All of them can when this is null.
  final Set<String>? usable;

  /// Goes above the emotes and scrolls away with them, since the menu has little
  /// room on a small phone on its side.
  final Widget? header;

  const EmoteMenuSection({
    super.key,
    required this.chatStore,
    required this.emotes,
    this.usable,
    this.header,
  });

  @override
  State<EmoteMenuSection> createState() => _EmoteMenuSectionState();
}

class _EmoteMenuSectionState extends State<EmoteMenuSection>
    with AutomaticKeepAliveClientMixin {
  @override
  Widget build(BuildContext context) {
    super.build(context);

    return CustomScrollView(
      semanticChildCount: widget.emotes.length,
      slivers: [
        SliverToBoxAdapter(child: widget.header),
        SliverPadding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom,
          ),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: context.isPortrait
                  ? 8
                  : context.settingsStore.showVideo
                  ? 6
                  : 16,
            ),
            itemBuilder: (context, index) {
              final emote = widget.emotes[index];
              final isUsable = widget.usable?.contains(emote.url) ?? true;

              return InkWell(
                onTap: isUsable ? () => widget.chatStore.addEmote(emote) : null,
                onLongPress: () {
                  HapticFeedback.lightImpact();

                  IRCMessage.showEmoteDetailsBottomSheet(
                    context,
                    emote: emote,
                    launchExternal: widget.chatStore.settings.launchUrlExternal,
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.all(5.0),
                  child: Center(
                    child: Semantics(
                      label: emote.name,
                      child: FrostyCachedNetworkImage(
                        imageUrl: emote.url,
                        height: emote.height?.toDouble() ?? defaultEmoteSize,
                        width: emote.width?.toDouble(),
                        color: isUsable
                            ? null
                            : const Color.fromRGBO(255, 255, 255, 0.5),
                        colorBlendMode: isUsable ? null : BlendMode.modulate,
                      ),
                    ),
                  ),
                ),
              );
            },
            itemCount: widget.emotes.length,
          ),
        ),
      ],
    );
  }

  @override
  bool get wantKeepAlive => true;
}

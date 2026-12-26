import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/models/channel.dart';
import 'package:frosty/screens/channel/channel.dart';
import 'package:frosty/screens/home/search/search_store.dart';
import 'package:frosty/utils.dart';
import 'package:frosty/utils/modal_bottom_sheet.dart';
import 'package:frosty/widgets/alert_message.dart';
import 'package:frosty/widgets/live_indicator.dart';
import 'package:frosty/widgets/profile_picture.dart';
import 'package:frosty/widgets/skeleton_loader.dart';
import 'package:frosty/widgets/uptime.dart';
import 'package:frosty/widgets/user_actions_modal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobx/mobx.dart';

class SearchResultsChannels extends StatefulWidget {
  final SearchStore searchStore;
  final String query;

  const SearchResultsChannels({
    super.key,
    required this.searchStore,
    required this.query,
  });

  @override
  State<SearchResultsChannels> createState() => _SearchResultsChannelsState();
}

class _SearchResultsChannelsState extends State<SearchResultsChannels> {
  /// The channel being looked up by name, if any. A tap on another one takes
  /// its place.
  String? _lookingUp;

  Future<void> _handleSearch(BuildContext context, String search) async {
    if (_lookingUp == search) return;
    setState(() => _lookingUp = search);
    widget.searchStore.finishSearch();

    try {
      final channelInfo = await widget.searchStore.searchChannel(search);

      if (!context.mounted || _lookingUp != search) return;

      Navigator.push(
        context,
        MaterialPageRoute(
          settings: const RouteSettings(name: VideoChat.routeName),
          builder: (context) => VideoChat(
            userId: channelInfo.broadcasterId,
            userName: channelInfo.broadcasterName,
            userLogin: channelInfo.broadcasterLogin,
          ),
        ),
      );
    } on LoginEndedException {
      // The dialog says so.
    } on ApiException catch (e) {
      debugPrint('Search channels ApiException: $e');
      // Twitch answers 400 to a name that no channel can have.
      final isNoChannel = e is BadRequestException || e.statusCode == 404;
      final snackBar = SnackBar(
        content: AlertMessage(
          message: isNoChannel
              ? 'There\'s no channel named "$search"'
              : e.message,
          centered: false,
        ),
      );
      if (!context.mounted || _lookingUp != search) return;
      ScaffoldMessenger.of(context).showSnackBar(snackBar);
    } catch (error) {
      debugPrint('Search channels error: $error');
      final snackBar = SnackBar(
        content: AlertMessage(
          message: 'Couldn\'t look up "$search"',
          centered: false,
        ),
      );
      if (!context.mounted || _lookingUp != search) return;
      ScaffoldMessenger.of(context).showSnackBar(snackBar);
    } finally {
      if (mounted && _lookingUp == search) setState(() => _lookingUp = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Observer(
      builder: (context) {
        final future = widget.searchStore.channelFuture;

        // Show skeletons immediately while waiting for debounce.
        if (future == null) {
          if (widget.searchStore.isSearching) {
            return SliverList.builder(
              itemCount: 8,
              itemBuilder: (context, index) =>
                  ChannelSkeletonLoader(index: index),
            );
          }
          return const SliverToBoxAdapter(child: SizedBox.shrink());
        }

        switch (future.status) {
          case FutureStatus.pending:
            return SliverList.builder(
              itemCount: 8,
              itemBuilder: (context, index) =>
                  ChannelSkeletonLoader(index: index),
            );
          case FutureStatus.rejected:
            return const SliverToBoxAdapter(
              child: SizedBox(
                height: 100.0,
                child: AlertMessage(
                  message: "Couldn't load channels",
                  vertical: true,
                ),
              ),
            );
          case FutureStatus.fulfilled:
            final results = (future.result as List<ChannelQuery>).where(
              (channel) => !widget.searchStore.authStore.user.blockedUsers
                  .map((blockedUser) => blockedUser.userId)
                  .contains(channel.id),
            );

            return SliverList.list(
              children: [
                ...results.map((channel) {
                  final displayName = getReadableName(
                    channel.displayName,
                    channel.broadcasterLogin,
                  );

                  return InkWell(
                    onTap: () {
                      widget.searchStore.finishSearch();
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          settings: const RouteSettings(
                            name: VideoChat.routeName,
                          ),
                          builder: (context) => VideoChat(
                            userId: channel.id,
                            userName: channel.displayName,
                            userLogin: channel.broadcasterLogin,
                          ),
                        ),
                      );
                    },
                    onLongPress: () {
                      HapticFeedback.mediumImpact();

                      showModalBottomSheetWithProperFocus(
                        context: context,
                        builder: (context) => UserActionsModal(
                          authStore: widget.searchStore.authStore,
                          name: displayName,
                          userLogin: channel.broadcasterLogin,
                          userId: channel.id,
                        ),
                      );
                    },
                    child: ListTile(
                      title: Text(displayName),
                      leading: ProfilePicture(
                        userLogin: channel.broadcasterLogin,
                        radius: 16,
                      ),
                      subtitle: channel.isLive
                          ? Row(
                              spacing: 6,
                              children: [
                                const LiveIndicator(),
                                Uptime(startTime: channel.startedAt),
                              ],
                            )
                          : null,
                    ),
                  );
                }),
                ListTile(
                  title: Text('Go to channel "${widget.query}"'),
                  onTap: () => _handleSearch(context, widget.query),
                  trailing: _lookingUp == widget.query
                      ? const SizedBox.square(
                          dimension: 24,
                          child: Padding(
                            padding: EdgeInsets.all(4),
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : const Icon(Icons.chevron_right_rounded),
                ),
              ],
            );
        }
      },
    );
  }
}

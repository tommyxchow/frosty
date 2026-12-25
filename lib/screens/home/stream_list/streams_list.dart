import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/screens/home/load_error.dart';
import 'package:frosty/screens/home/reload_when_stale.dart';
import 'package:frosty/screens/home/stream_list/large_stream_card.dart';
import 'package:frosty/screens/home/stream_list/offline_channel_card.dart';
import 'package:frosty/screens/home/stream_list/stream_card.dart';
import 'package:frosty/screens/home/stream_list/stream_list_store.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:frosty/widgets/alert_message.dart';
import 'package:frosty/widgets/expandable_section_header.dart';
import 'package:frosty/widgets/frosty_scrollbar.dart';
import 'package:frosty/widgets/scroll_to_top_button.dart';
import 'package:frosty/widgets/section_header.dart';
import 'package:frosty/widgets/skeleton_loader.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// A widget that displays a list of followed or top streams based on the provided [listType].
/// For a widget that displays the top streams under a category, refer to [CategoryStreams].
class StreamsList extends StatefulWidget {
  /// The type of list to display.
  final ListType listType;

  final String? categoryId;

  /// The scroll controller to use for scroll to top functionality.
  final ScrollController? scrollController;

  final bool showJumpButton;

  /// Whether this is the open one of the lists that someone swipes between.
  final bool isOpen;

  /// The list to show, when a page also uses it for something else. The page
  /// then disposes it. Without one, this makes its own.
  final ListStore? store;

  /// The clock, which a test can set.
  final DateTime Function() now;

  const StreamsList({
    super.key,
    required this.listType,
    this.categoryId,
    this.scrollController,
    this.showJumpButton = false,
    this.isOpen = true,
    this.store,
    this.now = DateTime.now,
  });

  @override
  State<StreamsList> createState() => _StreamsListState();
}

class _StreamsListState extends State<StreamsList>
    with AutomaticKeepAliveClientMixin {
  late final ListStore _listStore;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();

    _listStore =
        widget.store ??
        ListStore(
          authStore: context.read<AuthStore>(),
          settingsStore: context.read<SettingsStore>(),
          twitchApi: context.read<TwitchApi>(),
          listType: widget.listType,
          categoryId: widget.categoryId,
          scrollController: widget.scrollController,
          now: widget.now,
        );
  }

  @override
  void dispose() {
    if (widget.store == null) _listStore.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    return ReloadWhenStale(
      scrollController: _listStore.scrollController,
      isOpen: widget.isOpen,
      reloadIfStale: _listStore.checkLastTimeRefreshedAndUpdate,
      onScrollEnd: _listStore.retryFailedPages,
      child: _buildList(context),
    );
  }

  /// The height of what lies over the top of the list, below the status bar.
  double get _extraTopPadding => switch (widget.listType) {
    ListType.followed => 0,
    ListType.top => kToolbarHeight,
    ListType.category =>
      // A category that can't be loaded leaves its place to the streams.
      _listStore.categoryDetails == null && !_listStore.isCategoryDetailsLoading
          ? kToolbarHeight
          : kToolbarHeight + 122,
  };

  Widget _buildList(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top + _extraTopPadding;

    return RefreshIndicator.adaptive(
      edgeOffset: topPadding,
      onRefresh: () async {
        HapticFeedback.lightImpact();

        await _listStore.refreshStreams();

        if (_listStore.error case final error? when context.mounted) {
          showLoadError(context, error);
        }
      },
      child: Observer(
        builder: (_) {
          final extraTopPadding = _extraTopPadding;
          if (_listStore.isLoadingFirstStreams) {
            // Show skeleton loaders while loading
            final settingsStore = context.watch<SettingsStore>();
            final isLargeCard = settingsStore.largeStreamCard;
            final isFollowingTab = widget.listType == ListType.followed;
            final pinnedChannelCount = settingsStore.pinnedChannelIds.length;

            return CustomScrollView(
              slivers: [
                // Add padding for app bar
                SliverTopPadding(extraTopPadding: extraTopPadding),

                // Show pinned section if following tab and has pinned channels
                if (isFollowingTab && pinnedChannelCount > 0) ...[
                  SliverToBoxAdapter(
                    child: Builder(
                      builder: (context) => SectionHeader(
                        'Pinned',
                        isFirst: true,
                        padding: EdgeInsets.fromLTRB(
                          16 + MediaQuery.of(context).padding.left,
                          8,
                          16 + MediaQuery.of(context).padding.right,
                          8,
                        ),
                      ),
                    ),
                  ),
                  SliverList.builder(
                    itemCount: pinnedChannelCount,
                    itemBuilder: (context, index) {
                      if (isLargeCard) {
                        return LargeStreamCardSkeletonLoader(
                          showThumbnail: settingsStore.showThumbnails,
                          showCategory: widget.listType != ListType.category,
                        );
                      } else {
                        return StreamCardSkeletonLoader(
                          showThumbnail: settingsStore.showThumbnails,
                          showCategory: widget.listType != ListType.category,
                        );
                      }
                    },
                  ),
                  SliverToBoxAdapter(
                    child: Builder(
                      builder: (context) => SectionHeader(
                        'All',
                        isFirst: true,
                        padding: EdgeInsets.fromLTRB(
                          16 + MediaQuery.of(context).padding.left,
                          8,
                          16 + MediaQuery.of(context).padding.right,
                          8,
                        ),
                      ),
                    ),
                  ),
                ],

                SliverList.builder(
                  itemCount: isFollowingTab && pinnedChannelCount > 0 ? 5 : 8,
                  itemBuilder: (context, index) {
                    if (isLargeCard) {
                      return LargeStreamCardSkeletonLoader(
                        showThumbnail: settingsStore.showThumbnails,
                        showCategory: widget.listType != ListType.category,
                      );
                    } else {
                      return StreamCardSkeletonLoader(
                        showThumbnail: settingsStore.showThumbnails,
                        showCategory: widget.listType != ListType.category,
                      );
                    }
                  },
                ),
                SliverBottomPadding(),
              ],
            );
          }

          final settingsStore = context.watch<SettingsStore>();

          final unpinnedStreams = _listStore.unpinnedStreams;

          final isFollowingTab = widget.listType == ListType.followed;

          // What to say in place of the streams when there are none.
          Widget? statusWidget;
          if (unpinnedStreams.isEmpty &&
              (_listStore.streamsError != null ||
                  !isFollowingTab ||
                  _listStore.allPinnedChannels.isEmpty)) {
            statusWidget = AlertMessage(
              message:
                  _listStore.streamsError ??
                  switch (widget.listType) {
                    ListType.followed => 'No one you follow is live',
                    ListType.top => 'No top streams',
                    ListType.category => 'No live streams',
                  },
              vertical: true,
              action: _listStore.streamsError == null
                  ? null
                  : RetryButton(
                      isLoading: _listStore.isAllStreamsLoading,
                      onPressed: _listStore.refreshStreams,
                    ),
            );

            // The followed list still has its other sections.
            if (!isFollowingTab) {
              return CustomScrollView(
                slivers: [
                  SliverFillRemaining(child: Center(child: statusWidget)),
                ],
              );
            }
          }

          return Stack(
            alignment: AlignmentDirectional.bottomCenter,
            children: [
              Column(
                children: [
                  Expanded(
                    child: FrostyScrollbar(
                      controller: _listStore.scrollController,
                      padding: EdgeInsets.only(
                        top:
                            MediaQuery.of(context).padding.top +
                            extraTopPadding,
                        bottom: MediaQuery.of(context).padding.bottom,
                      ),
                      child: CustomScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        controller: _listStore.scrollController,
                        slivers: [
                          SliverTopPadding(extraTopPadding: extraTopPadding),
                          if (isFollowingTab &&
                              (_listStore.allPinnedChannels.isNotEmpty ||
                                  _listStore.pinnedStreamsError != null)) ...[
                            SliverToBoxAdapter(
                              child: Builder(
                                builder: (context) => SectionHeader(
                                  'Pinned',
                                  isFirst: true,
                                  padding: EdgeInsets.fromLTRB(
                                    16 + MediaQuery.of(context).padding.left,
                                    8,
                                    16 + MediaQuery.of(context).padding.right,
                                    8,
                                  ),
                                ),
                              ),
                            ),
                            Observer(
                              builder: (context) {
                                // Show actual pinned channels (live streams only)
                                return SliverList.builder(
                                  itemCount:
                                      _listStore.allPinnedChannels.length,
                                  itemBuilder: (context, index) {
                                    final stream =
                                        _listStore.allPinnedChannels[index];
                                    return Observer(
                                      builder: (context) {
                                        // Only live stream cards since we removed offline pinned channels
                                        return settingsStore.largeStreamCard
                                            ? LargeStreamCard(
                                                key: ValueKey(stream.userId),
                                                streamInfo: stream,
                                                showThumbnail: context
                                                    .read<SettingsStore>()
                                                    .showThumbnails,
                                                showCategory:
                                                    widget.categoryId == null,
                                                showPinOption: true,
                                                isPinned: true,
                                              )
                                            : StreamCard(
                                                key: ValueKey(stream.userId),
                                                streamInfo: stream,
                                                showThumbnail: context
                                                    .read<SettingsStore>()
                                                    .showThumbnails,
                                                showCategory:
                                                    widget.categoryId == null,
                                                showPinOption: true,
                                                isPinned: true,
                                              );
                                      },
                                    );
                                  },
                                );
                              },
                            ),
                            if (_listStore.pinnedStreamsError != null)
                              SliverMessage(
                                _listStore.pinnedStreamsError,
                                action: RetryButton(
                                  isLoading: _listStore.isPinnedStreamsLoading,
                                  onPressed: _listStore.getPinnedStreams,
                                ),
                              ),
                            SliverToBoxAdapter(
                              child: Builder(
                                builder: (context) => SectionHeader(
                                  'All',
                                  isFirst: true,
                                  padding: EdgeInsets.fromLTRB(
                                    16 + MediaQuery.of(context).padding.left,
                                    8,
                                    16 + MediaQuery.of(context).padding.right,
                                    8,
                                  ),
                                ),
                              ),
                            ),
                          ],
                          SliverList.builder(
                            itemCount: unpinnedStreams.length,
                            itemBuilder: (context, index) {
                              if (index > unpinnedStreams.length - 10 &&
                                  _listStore.hasMore &&
                                  !_listStore.nextPageFailed) {
                                _listStore.getStreams();
                              }
                              return Observer(
                                builder: (context) =>
                                    settingsStore.largeStreamCard
                                    ? LargeStreamCard(
                                        key: ValueKey(
                                          unpinnedStreams[index].userId,
                                        ),
                                        streamInfo: unpinnedStreams[index],
                                        showThumbnail:
                                            settingsStore.showThumbnails,
                                        showCategory: widget.categoryId == null,
                                        showPinOption: isFollowingTab,
                                        isPinned: false,
                                      )
                                    : StreamCard(
                                        key: ValueKey(
                                          unpinnedStreams[index].userId,
                                        ),
                                        streamInfo: unpinnedStreams[index],
                                        showThumbnail:
                                            settingsStore.showThumbnails,
                                        showCategory: widget.categoryId == null,
                                        showPinOption: isFollowingTab,
                                        isPinned: false,
                                      ),
                              );
                            },
                          ),
                          if (statusWidget != null)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 48,
                                ),
                                child: statusWidget,
                              ),
                            )
                          else if (_listStore.nextPageFailed)
                            SliverMessage(
                              _listStore.streamsError,
                              action: RetryButton(
                                isLoading: _listStore.isAllStreamsLoading,
                                onPressed: _listStore.getStreams,
                              ),
                            ),
                          // Add offline followed channels section for following tab
                          if (isFollowingTab) ...[
                            SliverToBoxAdapter(
                              child: Observer(
                                builder: (context) => ExpandableSectionHeader(
                                  'Offline',
                                  isFirst: true,
                                  padding: EdgeInsets.fromLTRB(
                                    16 + MediaQuery.of(context).padding.left,
                                    16,
                                    16 + MediaQuery.of(context).padding.right,
                                    8,
                                  ),
                                  isExpanded:
                                      _listStore.isOfflineChannelsExpanded,
                                  onToggle: () =>
                                      _listStore.isOfflineChannelsExpanded =
                                          !_listStore.isOfflineChannelsExpanded,
                                ),
                              ),
                            ),
                            if (_listStore.isOfflineChannelsExpanded) ...[
                              SliverList.builder(
                                itemCount: _listStore.offlineChannels.length,
                                itemBuilder: (context, index) {
                                  // Load more offline channels when nearing the end
                                  if (index >
                                          _listStore.offlineChannels.length -
                                              5 &&
                                      _listStore.hasMoreOfflineChannels &&
                                      _listStore.offlineChannelsError == null) {
                                    _listStore.getOfflineChannels();
                                  }

                                  return Observer(
                                    builder: (context) {
                                      final channel =
                                          _listStore.offlineChannels[index];
                                      final isPinned = settingsStore
                                          .pinnedChannelIds
                                          .contains(channel.broadcasterId);

                                      return OfflineChannelCard(
                                        key: ValueKey(channel.broadcasterId),
                                        channelInfo: channel,
                                        // Unpinning works from here, but only
                                        // a live channel can be pinned.
                                        showPinOption: isPinned,
                                        isPinned: isPinned,
                                      );
                                    },
                                  );
                                },
                              ),
                              if (_listStore.offlineChannelsError != null)
                                SliverMessage(
                                  _listStore.offlineChannelsError,
                                  action: RetryButton(
                                    isLoading:
                                        _listStore.isOfflineChannelsLoading,
                                    onPressed: _listStore.getOfflineChannels,
                                  ),
                                ),
                            ],
                          ],
                          // Add padding for bottom navigation bar
                          const SliverBottomPadding(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (widget.showJumpButton)
                Observer(
                  builder: (context) => AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    child: _listStore.showJumpButton
                        ? ScrollToTopButton(
                            scrollController: _listStore.scrollController!,
                          )
                        : null,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Helper widget for consistent top padding in sliver lists
class SliverTopPadding extends StatelessWidget {
  final double extraTopPadding;

  const SliverTopPadding({super.key, this.extraTopPadding = 0.0});

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: SizedBox(
        height: MediaQuery.of(context).padding.top + extraTopPadding,
      ),
    );
  }
}

/// Says what went wrong with one part of a list, next to the rows it does have.
class SliverMessage extends StatelessWidget {
  final String? message;
  final Widget? action;

  const SliverMessage(this.message, {super.key, this.action});

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: AlertMessage(
        message: message ?? '',
        action: action,
        padding: EdgeInsets.fromLTRB(
          16 + MediaQuery.of(context).padding.left,
          16,
          16 + MediaQuery.of(context).padding.right,
          16,
        ),
      ),
    );
  }
}

/// Helper widget for consistent bottom padding in sliver lists
class SliverBottomPadding extends StatelessWidget {
  const SliverBottomPadding({super.key});

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: SizedBox(height: MediaQuery.of(context).padding.bottom),
    );
  }
}

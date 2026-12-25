import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/models/category.dart';
import 'package:frosty/models/followed_channel.dart';
import 'package:frosty/models/stream.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:mobx/mobx.dart';

part 'stream_list_store.g.dart';

class ListStore = ListStoreBase with _$ListStore;

abstract class ListStoreBase with Store {
  /// The authentication store.
  final AuthStore authStore;

  final SettingsStore settingsStore;

  /// Twitch API service class for making requests.
  final TwitchApi twitchApi;

  /// The type of list that this store is handling.
  final ListType listType;

  /// The category id to use when fetching streams if the [listType] is [ListType.category].
  final String? categoryId;

  /// The scroll controller used for handling scroll to top (if provided).
  /// If provided, will use the [ScrollToTop] widget to scroll to the top of the list instead of the bottom tab bar.
  final ScrollController? scrollController;

  /// The pagination cursor for the streams.
  String? _streamsCursor;

  /// The pagination cursor for the offline followed channels.
  String? _offlineChannelsCursor;

  /// The clock, which a test can set.
  final DateTime Function() now;

  /// The last time the streams were refreshed/updated.
  DateTime lastTimeRefreshed;

  /// Returns whether or not there are more streams and loading status for pagination.
  @computed
  bool get hasMore => isLoading == false && _streamsCursor != null;

  @computed
  bool get isLoading =>
      _isAllStreamsLoading ||
      _isPinnedStreamsLoading ||
      _isCategoryDetailsLoading ||
      _isOfflineChannelsLoading;

  /// The loading status for pagination.

  /// The list of the fetched streams.
  @readonly
  var _allStreams = ObservableList<StreamTwitch>();

  @readonly
  bool _isAllStreamsLoading = false;

  @readonly
  var _pinnedStreams = ObservableList<StreamTwitch>();

  @readonly
  bool _isPinnedStreamsLoading = false;

  @readonly
  CategoryTwitch? _categoryDetails;

  @readonly
  var _isCategoryDetailsLoading = false;

  /// The list of offline followed channels.
  @readonly
  var _allOfflineChannels = ObservableList<FollowedChannel>();

  @readonly
  bool _isOfflineChannelsLoading = false;

  /// Whether or not there are more offline channels for pagination.
  @computed
  bool get hasMoreOfflineChannels =>
      _isOfflineChannelsLoading == false && _offlineChannelsCursor != null;

  /// Whether or not the scroll to top button is visible.
  @observable
  var showJumpButton = false;

  /// Whether the offline channels section is expanded.
  @observable
  var isOfflineChannelsExpanded = false;

  /// The list of the fetched streams with blocked users filtered out.
  @computed
  ObservableList<StreamTwitch> get streams => _allStreams
      .where(
        (streamInfo) => !authStore.user.blockedUsers
            .map((blockedUser) => blockedUser.userId)
            .contains(streamInfo.userId),
      )
      .toList()
      .asObservable();

  /// All pinned channels (only live streams).
  @computed
  List<dynamic> get allPinnedChannels {
    final blockedUserIds = authStore.user.blockedUsers
        .map((blockedUser) => blockedUser.userId)
        .toSet();

    // Get live pinned streams only
    return _pinnedStreams
        .where((stream) => !blockedUserIds.contains(stream.userId))
        .toList();
  }

  /// The list of offline followed channels with blocked users filtered out
  /// and excluding channels that are currently live or pinned.
  @computed
  ObservableList<FollowedChannel> get offlineChannels {
    final liveChannelIds = streams.map((stream) => stream.userId).toSet();
    final pinnedChannelIds = settingsStore.pinnedChannelIds.toSet();
    final blockedUserIds = authStore.user.blockedUsers
        .map((blockedUser) => blockedUser.userId)
        .toSet();

    return _allOfflineChannels
        .where(
          (channel) =>
              !liveChannelIds.contains(channel.broadcasterId) &&
              !pinnedChannelIds.contains(channel.broadcasterId) &&
              !blockedUserIds.contains(channel.broadcasterId),
        )
        .toList()
        .asObservable();
  }

  /// What went wrong the last time each part of the page was loaded, if
  /// anything. They are apart so that one part can't hide or forget what
  /// happened to another.
  @readonly
  String? _streamsError;

  @readonly
  String? _pinnedStreamsError;

  @readonly
  String? _offlineChannelsError;

  /// Whether the page after the loaded streams failed to load. Rows then stop
  /// asking for it, since a list without a connection would ask forever.
  @readonly
  var _nextPageFailed = false;

  /// The error message to show if any. Will be non-null if there is an error.
  @computed
  String? get error =>
      _streamsError ?? _pinnedStreamsError ?? _offlineChannelsError;

  ReactionDisposer? _pinnedStreamsReactionDisposer;
  ReactionDisposer? _offlineChannelsExpansionDisposer;

  ListStoreBase({
    required this.authStore,
    required this.settingsStore,
    required this.twitchApi,
    required this.listType,
    this.categoryId,
    this.scrollController,
    this.now = DateTime.now,
  }) : lastTimeRefreshed = now() {
    if (scrollController != null) {
      scrollController!.addListener(() {
        if (scrollController!.position.atEdge ||
            scrollController!.position.outOfRange) {
          showJumpButton = false;
        } else {
          showJumpButton = true;
        }
      });
    }

    if (listType == ListType.followed) {
      _pinnedStreamsReactionDisposer = reaction(
        (_) => settingsStore.pinnedChannelIds,
        (_) => getPinnedStreams(),
      );

      getPinnedStreams();

      // Fetch offline channels only when expanded
      _offlineChannelsExpansionDisposer = reaction(
        (_) => isOfflineChannelsExpanded,
        (expanded) {
          if (expanded) {
            // Fetch offline channels when expanded (only if not already loaded)
            if (_allOfflineChannels.isEmpty) {
              getOfflineChannels();
            }
          } else {
            // Clear offline channels when collapsed to save memory
            _allOfflineChannels.clear();
            _offlineChannelsCursor = null;
            _offlineChannelsError = null;
          }
        },
      );
    }

    if (listType == ListType.category) {
      _getCategoryDetails();
    }

    getStreams();
  }

  /// Fetches the next page of streams, or the first one [fromStart].
  @action
  Future<void> getStreams({bool fromStart = false}) async {
    final cursor = fromStart ? null : _streamsCursor;
    _isAllStreamsLoading = true;

    try {
      final StreamsTwitch newStreams;
      switch (listType) {
        case ListType.followed:
          newStreams = await twitchApi.getFollowedStreams(
            id: authStore.user.details!.id,
            cursor: cursor,
          );
          break;
        case ListType.top:
          newStreams = await twitchApi.getTopStreams(cursor: cursor);
          break;
        case ListType.category:
          newStreams = await twitchApi.getStreamsUnderCategory(
            gameId: categoryId!,
            cursor: cursor,
          );
          break;
      }

      if (cursor == null) {
        _allStreams = newStreams.data.asObservable();
      } else {
        _allStreams.addAll(newStreams.data);
      }
      _streamsCursor = newStreams.pagination['cursor'];

      _streamsError = null;
      _nextPageFailed = false;
    } on SocketException {
      _streamsError = 'Unable to connect to Twitch';
      debugPrint('Streams SocketException: No internet connection');
    } on ApiException catch (e) {
      _streamsError = e.message;
      debugPrint('Streams ApiException: $e');
    } catch (e) {
      _streamsError = 'Something went wrong loading streams';
      debugPrint('Streams error: $e');
    }

    if (_streamsError != null && cursor != null) _nextPageFailed = true;
    _isAllStreamsLoading = false;
  }

  @action
  Future<void> getPinnedStreams() async {
    if (settingsStore.pinnedChannelIds.isEmpty) {
      _pinnedStreams.clear();
      _pinnedStreamsError = null;
      return;
    }

    _isPinnedStreamsLoading = true;

    try {
      _pinnedStreams = (await twitchApi.getStreamsByIds(
        userIds: settingsStore.pinnedChannelIds,
      )).data.asObservable();

      _pinnedStreamsError = null;
    } on SocketException {
      _pinnedStreamsError = 'Unable to connect to Twitch';
      debugPrint('Pinned streams SocketException: No internet connection');
    } on ApiException catch (e) {
      _pinnedStreamsError = e.message;
      debugPrint('Pinned streams ApiException: $e');
    } catch (e) {
      _pinnedStreamsError = 'Something went wrong loading pinned streams';
      debugPrint('Pinned streams error: $e');
    }

    _isPinnedStreamsLoading = false;
  }

  @action
  Future<void> getOfflineChannels({bool fromStart = false}) async {
    final cursor = fromStart ? null : _offlineChannelsCursor;
    _isOfflineChannelsLoading = true;

    try {
      final followedChannels = await twitchApi.getFollowedChannels(
        userId: authStore.user.details!.id,
        cursor: cursor,
      );

      if (cursor == null) {
        _allOfflineChannels = followedChannels.data.asObservable();
      } else {
        _allOfflineChannels.addAll(followedChannels.data);
      }
      _offlineChannelsCursor = followedChannels.pagination['cursor'];

      _offlineChannelsError = null;
    } on SocketException {
      _offlineChannelsError = 'Unable to connect to Twitch';
      debugPrint('Offline channels SocketException: No internet connection');
    } on ApiException catch (e) {
      _offlineChannelsError = e.message;
      debugPrint('Offline channels ApiException: $e');
    } catch (e) {
      _offlineChannelsError = 'Something went wrong loading offline channels';
      debugPrint('Offline channels error: $e');
    }

    _isOfflineChannelsLoading = false;
  }

  /// Tries again to load what failed below the rows, after a person scrolled.
  void retryFailedPages() {
    if (_nextPageFailed && hasMore) getStreams();
    if (isOfflineChannelsExpanded &&
        _offlineChannelsError != null &&
        !_isOfflineChannelsLoading) {
      getOfflineChannels();
    }
  }

  /// Fetches everything on the page again from the start.
  @action
  Future<void> refreshStreams() async {
    if (listType == ListType.followed) {
      await getPinnedStreams();

      // Only refresh offline channels if they are currently expanded
      if (isOfflineChannelsExpanded) {
        await getOfflineChannels(fromStart: true);
      }
    }

    await getStreams(fromStart: true);
  }

  @action
  Future<void> _getCategoryDetails() async {
    if (categoryId == null) return;

    _isCategoryDetailsLoading = true;

    final categoryDetails = await twitchApi.getCategory(gameId: categoryId!);

    _categoryDetails = categoryDetails.data.first;

    _isCategoryDetailsLoading = false;
  }

  /// Checks the last time the streams were refreshed and updates them if it has been more than 5 minutes.
  void checkLastTimeRefreshedAndUpdate() {
    final now = this.now();
    final difference = now.difference(lastTimeRefreshed);

    if (difference.inMinutes >= 5) refreshStreams();

    lastTimeRefreshed = now;
  }

  void dispose() {
    _pinnedStreamsReactionDisposer?.call();
    _offlineChannelsExpansionDisposer?.call();

    scrollController?.dispose();
  }
}

/// The possible types of lists that can be displayed.
///
/// [ListType.followed] is the list of streams that the user is following.
/// [ListType.top] is the list of top streams.
/// [ListType.category] is the list of streams under a category.
enum ListType { followed, top, category }

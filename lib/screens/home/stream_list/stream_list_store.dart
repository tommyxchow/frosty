import 'package:flutter/widgets.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/models/category.dart';
import 'package:frosty/models/followed_channel.dart';
import 'package:frosty/models/stream.dart';
import 'package:frosty/screens/home/load_error.dart';
import 'package:frosty/screens/home/reload_when_stale.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:frosty/services/profile_pictures.dart';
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
  @observable
  String? _streamsCursor;

  /// The pagination cursor for the offline followed channels.
  @observable
  String? _offlineChannelsCursor;

  /// The clock, which a test can set.
  final DateTime Function() now;

  /// Counts the requests of each part of the page. Only the answer to the last
  /// one counts, since an older one is about a list that is gone.
  var _streamsRequest = 0;
  var _pinnedStreamsRequest = 0;
  var _offlineChannelsRequest = 0;

  /// How many times everything is being fetched again right now.
  var _refreshes = 0;

  /// The last time the streams were loaded from the start.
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

  /// Whether the streams have loaded before, even if nobody was live.
  @observable
  var _hasLoadedStreams = false;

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

  /// Pinned channels that weren't among the first offline ones, most likely
  /// because they aren't followed.
  @readonly
  var _otherPinnedChannels = <FollowedChannel>[];
  var _otherPinnedChannelsRequest = 0;

  @readonly
  bool _isOfflineChannelsLoading = false;

  /// Whether there is nothing to show yet, but there may be soon.
  @computed
  bool get isLoadingFirstStreams =>
      _streamsError == null &&
      (!_hasLoadedStreams ||
          _streamsCursor != null &&
              unpinnedStreams.isEmpty &&
              allPinnedChannels.isEmpty);

  /// Whether every live channel is known. Until then a followed channel that is
  /// missing from them may still be live.
  bool get _knowsLiveChannels => _hasLoadedStreams && _streamsCursor == null;

  /// Whether to load the next page of streams without a row asking for it: when
  /// all streams so far are filtered out, or to know who is offline.
  bool get _needsMoreStreams =>
      hasMore &&
      !_nextPageFailed &&
      (unpinnedStreams.isEmpty || isOfflineChannelsExpanded);

  bool get _needsMoreOfflineChannels =>
      isOfflineChannelsExpanded &&
      _knowsLiveChannels &&
      hasMoreOfflineChannels &&
      _offlineChannelsError == null &&
      offlineChannels.isEmpty;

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

  /// The [streams] without the pinned ones, which the followed list has in a
  /// section of their own.
  @computed
  List<StreamTwitch> get unpinnedStreams {
    if (listType != ListType.followed) return streams;

    final pinnedChannelIds = settingsStore.pinnedChannelIds.toSet();
    return streams
        .where((stream) => !pinnedChannelIds.contains(stream.userId))
        .toList();
  }

  /// The pinned channels that are live. One that was just pinned is here before
  /// Twitch answers, since the followed list already has it.
  @computed
  List<StreamTwitch> get allPinnedChannels {
    if (listType != ListType.followed) return const [];

    final blockedUserIds = authStore.user.blockedUsers
        .map((blockedUser) => blockedUser.userId)
        .toSet();
    final remaining = settingsStore.pinnedChannelIds.toSet();

    return [..._pinnedStreams, ..._allStreams]
        .where(
          (stream) =>
              !blockedUserIds.contains(stream.userId) &&
              remaining.remove(stream.userId),
        )
        .toList();
  }

  /// The list of offline followed and pinned channels, with blocked users
  /// filtered out and excluding channels that are currently live.
  @computed
  ObservableList<FollowedChannel> get offlineChannels {
    if (!_knowsLiveChannels) return ObservableList();

    final liveChannelIds = {
      for (final stream in streams) stream.userId,
      for (final stream in allPinnedChannels) stream.userId,
    };
    final blockedUserIds = authStore.user.blockedUsers
        .map((blockedUser) => blockedUser.userId)
        .toSet();

    // Whether these are live is only in the answer about the pinned ones.
    final pinnedIds = _pinnedStreamsError == null && !_isPinnedStreamsLoading
        ? settingsStore.pinnedChannelIds.toSet()
        : const <String>{};
    final otherPinned = _otherPinnedChannels
        .where((channel) => pinnedIds.contains(channel.broadcasterId))
        .toList();
    final otherPinnedIds = {
      for (final channel in otherPinned) channel.broadcasterId,
    };

    // One that is followed further down has its date there.
    final followed = {
      for (final channel in _allOfflineChannels) channel.broadcasterId: channel,
    };

    return [
          for (final channel in otherPinned)
            followed[channel.broadcasterId] ?? channel,
          ..._allOfflineChannels.where(
            (channel) => !otherPinnedIds.contains(channel.broadcasterId),
          ),
        ]
        .where(
          (channel) =>
              !liveChannelIds.contains(channel.broadcasterId) &&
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

  /// Whether the streams failed because the login ended. A dialog says so, and
  /// a message about them would come on top of it.
  @observable
  var _hasLoginEnded = false;

  /// The error message to show if any. Will be non-null if there is an error.
  @computed
  String? get error => _hasLoginEnded
      ? null
      : _streamsError ?? _pinnedStreamsError ?? _offlineChannelsError;

  /// Whose channels to ask for. A request before this one can have found out
  /// that the login ended.
  String get _userId =>
      authStore.user.details?.id ?? (throw const LoginEndedException());

  ReactionDisposer? _pinnedStreamsReactionDisposer;
  ReactionDisposer? _offlineChannelsExpansionDisposer;
  late final ReactionDisposer _moreStreamsDisposer;
  late final ReactionDisposer _moreOfflineChannelsDisposer;

  ListStoreBase({
    required this.authStore,
    required this.settingsStore,
    required this.twitchApi,
    required this.listType,
    this.categoryId,
    this.scrollController,
    this.now = DateTime.now,
  }) : lastTimeRefreshed = now() {
    scrollController?.addListener(_updateJumpButton);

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
            // Nobody can be listed as offline without the live ones.
            if (!_knowsLiveChannels &&
                _streamsError != null &&
                !_isAllStreamsLoading) {
              getStreams();
            }
          } else {
            // Clear offline channels when collapsed to save memory, along
            // with any that are still on their way.
            _offlineChannelsRequest++;
            _isOfflineChannelsLoading = false;
            _allOfflineChannels.clear();
            _otherPinnedChannelsRequest++;
            _otherPinnedChannels = const [];
            _offlineChannelsCursor = null;
            _offlineChannelsError = null;
          }
        },
      );
    }

    if (listType == ListType.category) {
      _getCategoryDetails();
    }

    _moreStreamsDisposer = reaction((_) => _needsMoreStreams, (needsMore) {
      if (needsMore) getStreams();
    });
    _moreOfflineChannelsDisposer = reaction((_) => _needsMoreOfflineChannels, (
      needsMore,
    ) {
      if (needsMore) getOfflineChannels();
    });

    getStreams();
  }

  /// Fetches the next page of streams, or the first one [fromStart]. Returns
  /// what went wrong, unless a newer request has taken the place of this one or
  /// a dialog already says it.
  @action
  Future<String?> getStreams({bool fromStart = false}) async {
    final cursor = fromStart ? null : _streamsCursor;
    final request = ++_streamsRequest;
    _isAllStreamsLoading = true;

    try {
      final StreamsTwitch newStreams;
      switch (listType) {
        case ListType.followed:
          newStreams = await twitchApi.getFollowedStreams(
            id: _userId,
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

      if (request != _streamsRequest) return null;

      ProfilePictures.load(
        newStreams.data.map((stream) => stream.userLogin),
        twitchApi,
      );

      // A stream that lost viewers meanwhile can be on the next page again.
      final loaded = cursor == null ? <StreamTwitch>[] : _allStreams;
      final ids = {for (final stream in loaded) stream.userId};
      _allStreams = [
        ...loaded,
        ...newStreams.data.where((stream) => ids.add(stream.userId)),
      ].asObservable();
      // An empty page is the last, or this could go on asking forever.
      _streamsCursor = newStreams.data.isEmpty
          ? null
          : newStreams.pagination['cursor'];

      _hasLoadedStreams = true;
      if (cursor == null) lastTimeRefreshed = now();
      _streamsError = null;
      _hasLoginEnded = false;
      _nextPageFailed = false;
    } catch (e) {
      if (request != _streamsRequest) return null;
      _streamsError = describeLoadError(e, 'streams');
      _hasLoginEnded = e is LoginEndedException;
    }

    if (_streamsError != null && cursor != null) _nextPageFailed = true;
    _isAllStreamsLoading = false;
    return _hasLoginEnded ? null : _streamsError;
  }

  @action
  Future<void> getPinnedStreams() async {
    final request = ++_pinnedStreamsRequest;

    if (settingsStore.pinnedChannelIds.isEmpty) {
      _pinnedStreams.clear();
      _pinnedStreamsError = null;
      _isPinnedStreamsLoading = false;
      return;
    }

    _isPinnedStreamsLoading = true;

    try {
      final pinnedStreams = await twitchApi.getStreamsByIds(
        userIds: settingsStore.pinnedChannelIds,
      );
      if (request != _pinnedStreamsRequest) return;

      _pinnedStreams = pinnedStreams.data.asObservable();

      _pinnedStreamsError = null;
    } catch (e) {
      if (request != _pinnedStreamsRequest) return;
      _pinnedStreamsError = describeLoadError(e, 'pinned streams');
    }

    _isPinnedStreamsLoading = false;
  }

  @action
  Future<void> getOfflineChannels({bool fromStart = false}) async {
    final cursor = fromStart ? null : _offlineChannelsCursor;
    final request = ++_offlineChannelsRequest;
    _isOfflineChannelsLoading = true;

    try {
      final followedChannels = await twitchApi.getFollowedChannels(
        userId: _userId,
        cursor: cursor,
      );

      if (request != _offlineChannelsRequest) return;

      ProfilePictures.load(
        followedChannels.data.map((channel) => channel.broadcasterLogin),
        twitchApi,
      );

      final loaded = cursor == null ? <FollowedChannel>[] : _allOfflineChannels;
      final ids = {for (final channel in loaded) channel.broadcasterId};
      _allOfflineChannels = [
        ...loaded,
        ...followedChannels.data.where(
          (channel) => ids.add(channel.broadcasterId),
        ),
      ].asObservable();
      _offlineChannelsCursor = followedChannels.data.isEmpty
          ? null
          : followedChannels.pagination['cursor'];

      _offlineChannelsError = null;
      if (cursor == null) _getOtherPinnedChannels();
    } catch (e) {
      if (request != _offlineChannelsRequest) return;
      _offlineChannelsError = describeLoadError(e, 'offline channels');
    }

    _isOfflineChannelsLoading = false;
  }

  /// Looks up the pinned channels that aren't in the offline section by
  /// themselves, since only their ids are saved.
  @action
  Future<void> _getOtherPinnedChannels() async {
    final request = ++_otherPinnedChannelsRequest;
    final known = {
      for (final channel in _allOfflineChannels) channel.broadcasterId,
      for (final stream in allPinnedChannels) stream.userId,
    };
    final ids = settingsStore.pinnedChannelIds
        .where((id) => !known.contains(id))
        .take(100)
        .toList();
    var channels = const <FollowedChannel>[];
    if (ids.isNotEmpty) {
      try {
        final users = await twitchApi.getUsers(ids: ids);
        channels = [
          for (final user in users)
            FollowedChannel(
              broadcasterId: user.id,
              broadcasterLogin: user.login,
              broadcasterName: user.displayName,
              followedAt: null,
            ),
        ];
      } on ApiException catch (e) {
        // The section is worth showing without them.
        debugPrint('Looking up pinned channels failed: $e');
      }
    }
    if (request == _otherPinnedChannelsRequest) _otherPinnedChannels = channels;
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

  /// Fetches everything on the page again from the start. Returns what went
  /// wrong with the streams, if anything.
  @action
  Future<String?> refreshStreams() async {
    _refreshes++;

    if (listType == ListType.followed) {
      await getPinnedStreams();

      // Only refresh offline channels if they are currently expanded
      if (isOfflineChannelsExpanded) {
        await getOfflineChannels(fromStart: true);
      }
    }

    if (listType == ListType.category && _categoryDetails == null) {
      _getCategoryDetails();
    }

    final error = await getStreams(fromStart: true);
    _refreshes--;
    return error;
  }

  @action
  Future<void> _getCategoryDetails() async {
    if (categoryId == null) return;

    _isCategoryDetailsLoading = true;

    try {
      final categories = await twitchApi.getCategory(gameId: categoryId!);
      _categoryDetails = categories.data.firstOrNull;
    } catch (e) {
      // The streams are worth showing without the category's name.
      debugPrint('Loading the category failed: $e');
    }

    _isCategoryDetailsLoading = false;
  }

  /// Fetches the streams again if they are more than five minutes old, or never
  /// loaded. Returns what went wrong if the old ones are still shown.
  Future<FailedReload?> checkLastTimeRefreshedAndUpdate() async {
    final isOld = now().difference(lastTimeRefreshed).inMinutes >= 5;
    final neverLoaded = !_hasLoadedStreams && _streamsError != null;
    if (!isOld && !neverLoaded || _refreshes > 0) return null;

    final error = await refreshStreams();
    if (error == null || _allStreams.isEmpty) return null;
    return (error: error, loadedAt: lastTimeRefreshed);
  }

  void _updateJumpButton() {
    final position = scrollController!.position;
    showJumpButton = !position.atEdge && !position.outOfRange;
  }

  /// Leaves [scrollController] to whoever made it.
  void dispose() {
    scrollController?.removeListener(_updateJumpButton);
    _pinnedStreamsReactionDisposer?.call();
    _offlineChannelsExpansionDisposer?.call();
    _moreStreamsDisposer();
    _moreOfflineChannelsDisposer();
  }
}

/// The possible types of lists that can be displayed.
///
/// [ListType.followed] is the list of streams that the user is following.
/// [ListType.top] is the list of top streams.
/// [ListType.category] is the list of streams under a category.
enum ListType { followed, top, category }

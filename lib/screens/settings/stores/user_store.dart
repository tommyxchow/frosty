import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/models/user.dart';
import 'package:mobx/mobx.dart';

part 'user_store.g.dart';

class UserStore = UserStoreBase with _$UserStore;

abstract class UserStoreBase with Store {
  final TwitchApi twitchApi;

  /// Whether the active auth token includes Frosty's moderator OAuth scopes.
  final bool Function() hasModeratorScopes;

  /// The current user's info.
  @readonly
  UserTwitch? _details;

  /// The user's list of blocked users.
  @readonly
  var _blockedUsers = ObservableList<UserBlockedTwitch>();

  /// The list of channel IDs the user moderates.
  @readonly
  var _moderatedChannels = ObservableList<String>();

  /// People just blocked here, until a loaded block list has them too. One that
  /// was asked for before the block doesn't.
  final _justBlocked = <UserBlockedTwitch>[];

  /// Counts the block lists that were asked for, and which of them was the last
  /// to count. An older one can arrive late.
  var _blockedUsersLoads = 0;
  var _lastBlockedUsersLoad = 0;

  /// Goes up when the person is forgotten.
  var _generation = 0;

  Timer? _blockedUsersRetry;

  UserStoreBase({required this.twitchApi, required this.hasModeratorScopes});

  @action
  Future<void> init() async {
    // Get and update the current user's info.
    final generation = _generation;
    final details = await twitchApi.getUserInfo();
    // They signed out while it loaded.
    if (_generation != generation) return;
    if (details.id != _details?.id) _clearLists();
    _details = details;

    // Get and update non-critical user info.
    // Don't use await because having a huge list of blocked users will block the UI.
    unawaited(_loadBlockedUsers());
    // Never hit moderated-channels Helix without moderator scopes — that 401
    // is what nags non-mod users after an app upgrade.
    if (hasModeratorScopes()) {
      unawaited(refreshModeratedChannels());
    } else {
      _moderatedChannels = ObservableList<String>();
    }
  }

  @action
  Future<void> block({
    required String targetId,
    required String displayName,
  }) async {
    final id = _details?.id;
    if (!await twitchApi.blockUser(userId: targetId)) return;

    if (_details?.id != id) return;

    void show(UserBlockedTwitch blocked) {
      _justBlocked
        ..removeWhere((user) => user.userId == targetId)
        ..add(blocked);
      _showBlockedUsers([
        ..._blockedUsers.where((user) => user.userId != targetId),
        blocked,
      ]);
    }

    show(UserBlockedTwitch(targetId, displayName.toLowerCase(), displayName));

    // Chat hides messages by login, and the name shown can be another one.
    UserTwitch? user;
    try {
      user = await twitchApi.getUser(id: targetId);
    } on ApiException catch (e) {
      debugPrint('Failed to look up who was blocked: $e');
    }
    // Nothing to correct after signing out, unblocking them again, or loading
    // the list from Twitch.
    if (_details?.id != id) return;
    if (!_justBlocked.any((user) => user.userId == targetId)) return;

    if (user?.id == targetId) {
      show(UserBlockedTwitch(user!.id, user.login, user.displayName));
    } else {
      unawaited(_loadBlockedUsers());
    }
  }

  @action
  Future<void> unblock({required String targetId}) async {
    if (!await twitchApi.unblockUser(userId: targetId)) return;

    // Every list asked for so far still has them.
    _lastBlockedUsersLoad = _blockedUsersLoads;
    _justBlocked.removeWhere((user) => user.userId == targetId);
    _blockedUsers.removeWhere((user) => user.userId == targetId);
    unawaited(_loadBlockedUsers());
  }

  @action
  Future<void> refreshBlockedUsers() async {
    final id = _details?.id;
    if (id == null) return;

    final load = ++_blockedUsersLoads;
    final loaded = await twitchApi.getUserBlockedList(
      id: id,
      isStillWanted: () => _details?.id == id,
    );
    // They may have signed out while it loaded.
    if (_details?.id != id || load <= _lastBlockedUsersLoad) return;
    _lastBlockedUsersLoad = load;

    final loadedIds = {for (final user in loaded) user.userId};
    _justBlocked.removeWhere((user) => loadedIds.contains(user.userId));
    _showBlockedUsers([..._justBlocked, ...loaded]);
  }

  /// Loads the block list, and tries again until Twitch answers.
  Future<void> _loadBlockedUsers({int attempt = 0}) async {
    _blockedUsersRetry?.cancel();
    final id = _details?.id;
    try {
      await refreshBlockedUsers();
    } on UnauthorizedException {
      // Twitch won't show it to this sign-in, so asking again is no use.
    } on ApiException catch (e) {
      debugPrint('Failed to load blocked users: $e');
      if (_details?.id != id) return;
      _blockedUsersRetry?.cancel();
      _blockedUsersRetry = Timer(
        attempt < 5
            ? Duration(seconds: 10 << attempt)
            : const Duration(minutes: 5),
        () => _loadBlockedUsers(attempt: attempt + 1),
      );
    }
  }

  @action
  void _showBlockedUsers(List<UserBlockedTwitch> users) {
    _blockedUsers = ObservableList.of(
      users..sort((a, b) => a.userLogin.compareTo(b.userLogin)),
    );
  }

  /// Re-fetches which channels the user moderates. Mod status is otherwise only
  /// loaded once at login, so call this when entering a channel to reflect mod
  /// status granted or revoked since then. When Twitch doesn't answer, what was
  /// known before still counts, along with the pages that did load.
  @action
  Future<void> refreshModeratedChannels() async {
    final id = _details?.id;
    if (id == null || !hasModeratorScopes()) return;
    final loaded = <String>[];
    try {
      final channels = await twitchApi.getModeratedChannels(
        id: id,
        onPage: loaded.addAll,
      );
      // They may have signed out while it loaded.
      if (_details?.id == id) _moderatedChannels = channels.asObservable();
    } on ApiException catch (e) {
      debugPrint('Failed to get moderated channels: $e');
      if (_details?.id != id) return;
      _moderatedChannels = ObservableList.of({..._moderatedChannels, ...loaded});
    }
  }

  bool isModerator(String channelId) {
    return _moderatedChannels.contains(channelId);
  }

  /// Whether the logged-in user can moderate [channelId] — either a moderator
  /// of that channel or its broadcaster (the broadcaster isn't in their own
  /// moderator list but can still use the moderation endpoints).
  ///
  /// Role only — does not require moderator OAuth scopes. Use
  /// [canPerformModeratorActions] before calling Helix.
  bool canModerate(String channelId) =>
      _details?.id == channelId || isModerator(channelId);

  /// Role + moderator OAuth scopes — safe to call Helix mod endpoints.
  bool canPerformModeratorActions(String channelId) =>
      _details?.id != null && hasModeratorScopes() && canModerate(channelId);

  @action
  Future<bool> deleteMessage({
    required String broadcasterId,
    required String messageId,
  }) async {
    if (!canPerformModeratorActions(broadcasterId)) return false;
    return twitchApi.deleteChatMessage(
      broadcasterId: broadcasterId,
      moderatorId: _details!.id,
      messageId: messageId,
    );
  }

  @action
  Future<bool> banOrTimeoutUser({
    required String broadcasterId,
    required String userIdToBan,
    int? duration,
    String? reason,
  }) async {
    if (!canPerformModeratorActions(broadcasterId)) return false;
    return twitchApi.banUser(
      broadcasterId: broadcasterId,
      moderatorId: _details!.id,
      userIdToBan: userIdToBan,
      duration: duration,
      reason: reason,
    );
  }

  /// Removes a ban or timeout for [userIdToUnban] in the channel.
  @action
  Future<bool> unbanUser({
    required String broadcasterId,
    required String userIdToUnban,
  }) async {
    if (!canPerformModeratorActions(broadcasterId)) return false;
    return twitchApi.unbanUser(
      broadcasterId: broadcasterId,
      moderatorId: _details!.id,
      userId: userIdToUnban,
    );
  }

  @action
  void dispose() {
    _generation++;
    _details = null;
    _clearLists();
  }

  void _clearLists() {
    _blockedUsersRetry?.cancel();
    _justBlocked.clear();
    _blockedUsers.clear();
    _moderatedChannels.clear();
  }
}

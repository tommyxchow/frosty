import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:frosty/addresses.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/constants.dart';
import 'package:frosty/models/badges.dart';
import 'package:frosty/models/category.dart';
import 'package:frosty/models/channel.dart';
import 'package:frosty/models/emotes.dart';
import 'package:frosty/models/followed_channel.dart';
import 'package:frosty/models/shared_chat_session.dart';
import 'package:frosty/models/stream.dart';
import 'package:frosty/models/user.dart';

/// The Twitch service for making API calls.
class TwitchApi extends BaseApiClient {
  /// Twitch refuses a request about more.
  static const _maxIdsPerRequest = 100;

  TwitchApi(Dio dio) : super(dio, twitchHelixUrl);

  /// Returns a list of all Twitch global emotes.
  Future<List<Emote>> getEmotesGlobal() async {
    final data = await get<JsonMap>('/chat/emotes/global');

    return readReply(() {
      final decoded = data['data'] as JsonList;
      final emotes = decoded
          .map((emote) => EmoteTwitch.fromJson(emote))
          .toList();

      return emotes
          .map((emote) => Emote.fromTwitch(emote, EmoteType.twitchGlobal))
          .toList();
    });
  }

  /// Returns a list of a channel's Twitch emotes given their [id].
  Future<List<Emote>> getEmotesChannel({required String id}) async {
    final data = await get<JsonMap>(
      '/chat/emotes',
      queryParameters: {'broadcaster_id': id},
    );

    return readReply(() {
      final decoded = data['data'] as JsonList;
      final emotes = decoded
          .map((emote) => EmoteTwitch.fromJson(emote))
          .toList();

      return emotes.map((emote) {
        switch (emote.emoteType) {
          case 'bitstier':
            return Emote.fromTwitch(emote, EmoteType.twitchBits);
          case 'follower':
            return Emote.fromTwitch(emote, EmoteType.twitchFollower);
          case 'subscriptions':
            return Emote.fromTwitch(emote, EmoteType.twitchChannel);
          default:
            return Emote.fromTwitch(emote, EmoteType.twitchChannel);
        }
      }).toList();
    });
  }

  /// Returns the emotes of each of the [setIds], up to 25. A set without any is
  /// left out.
  Future<Map<String, List<Emote>>> getEmotesSets({
    required List<String> setIds,
  }) async {
    final data = await get<JsonMap>(
      '/chat/emotes/set',
      queryParameters: {
        'emote_set_id': setIds.length == 1 ? setIds.single : setIds,
      },
    );

    return readReply(() {
      final sets = <String, List<Emote>>{};
      for (final emote in _readOwnedEmotes(data)) {
        (sets[emote.emoteSetId ?? setIds.first] ??= []).add(_toOwned(emote));
      }
      return sets;
    });
  }

  /// Returns every emote someone may use in all chats, however they got it: by
  /// subscribing, in a hype train, with channel points or as everyone has it.
  ///
  /// Twitch gives a few at a time, so this can take dozens of requests. Each
  /// page goes to [onPage] as well, for when a later one fails. Once
  /// [isStillWanted] says no, like after signing out, no more are asked for.
  ///
  /// Needs the scopes of `TwitchFeature.everyEmote`.
  Future<List<Emote>> getUserEmotes({
    required String userId,
    void Function(List<Emote> emotes)? onPage,
    bool Function()? isStillWanted,
  }) async {
    final all = <Emote>[];
    String? cursor;
    while (true) {
      final (page, next) = await _askForPage(
        cursor,
        (cursor) => _getUserEmotesPage(userId: userId, cursor: cursor),
      );
      final emotes = page.map(_toOwned).toList();
      all.addAll(emotes);
      onPage?.call(emotes);
      // A page can be empty with more after it.
      if (next == null || next == cursor) return all;

      cursor = next;
      // Slow enough for the rate limit, like in getUserBlockedList.
      await Future.delayed(const Duration(milliseconds: 150));
      if (isStillWanted?.call() == false) return all;
    }
  }

  /// Returns the emotes someone may use in one channel because they follow it.
  ///
  /// Needs the scopes of `TwitchFeature.everyEmote`.
  Future<List<Emote>> getFollowerEmotes({
    required String userId,
    required String channelId,
  }) async {
    // Twitch puts them on the first page, among emotes from everywhere.
    final (page, _) = await _getUserEmotesPage(
      userId: userId,
      channelId: channelId,
    );
    return [
      for (final emote in page)
        if (emote.emoteType == 'follower' && emote.ownerId == channelId)
          _toOwned(emote),
    ];
  }

  Future<(List<EmoteTwitch>, String?)> _getUserEmotesPage({
    required String userId,
    String? channelId,
    String? cursor,
  }) async {
    final data = await get<JsonMap>(
      '/chat/emotes/user',
      queryParameters: {
        'user_id': userId,
        'broadcaster_id': ?channelId,
        'after': ?cursor,
      },
    );
    return readReply(
      () => (_readOwnedEmotes(data), data['pagination']?['cursor'] as String?),
    );
  }

  List<EmoteTwitch> _readOwnedEmotes(JsonMap data) {
    final all = data['data'] as JsonList;
    final emotes = <EmoteTwitch>[];
    for (final json in all) {
      try {
        emotes.add(EmoteTwitch.fromJson(json));
      } catch (_) {
        // One emote must not cost the others it came with.
        if (all.length == 1) rethrow;
      }
    }
    return emotes;
  }

  /// An emote someone may use, by how they got it.
  Emote _toOwned(EmoteTwitch emote) =>
      Emote.fromTwitch(emote, switch (emote.emoteType) {
        'globals' || 'smilies' => EmoteType.twitchGlobal,
        'subscriptions' => EmoteType.twitchSub,
        'follower' => EmoteType.twitchFollower,
        _ => EmoteType.twitchUnlocked,
      });

  /// Returns a map of global Twitch badges to their [Emote] object.
  Future<Map<String, ChatBadge>> getBadgesGlobal() async {
    final data = await get<JsonMap>('/chat/badges/global');

    return readReply(() {
      final result = <String, ChatBadge>{};
      final decoded = data['data'] as JsonList;

      for (final badge in decoded) {
        final id = badge['set_id'] as String;
        final versions = badge['versions'] as JsonList;

        for (final version in versions) {
          final badgeInfo = BadgeInfoTwitch.fromJson(version);
          result['$id/${badgeInfo.id}'] = ChatBadge.fromTwitch(badgeInfo);
        }
      }

      return result;
    });
  }

  /// Returns a map of a channel's Twitch badges to their [Emote] object.
  Future<Map<String, ChatBadge>> getBadgesChannel({required String id}) async {
    final data = await get<JsonMap>(
      '/chat/badges',
      queryParameters: {'broadcaster_id': id},
    );

    return readReply(() {
      final result = <String, ChatBadge>{};
      final decoded = data['data'] as JsonList;

      for (final badge in decoded) {
        final id = badge['set_id'] as String;
        final versions = badge['versions'] as JsonList;

        for (final version in versions) {
          final badgeInfo = BadgeInfoTwitch.fromJson(version);
          result['$id/${badgeInfo.id}'] = ChatBadge.fromTwitch(badgeInfo);
        }
      }

      return result;
    });
  }

  UserTwitch _readUser(JsonMap data) => readReply(() {
    final userData = data['data'] as JsonList;
    if (userData.isEmpty) throw const NotFoundException('User does not exist');
    return UserTwitch.fromJson(userData.first);
  });

  /// Returns the user's info given their token.
  Future<UserTwitch> getUserInfo() async {
    final data = await get<JsonMap>('/users');

    return _readUser(data);
  }

  /// Returns a token for an anonymous user.
  Future<String> getDefaultToken() async {
    // Use custom base URL for OAuth
    final data = await post<JsonMap>(
      '$twitchOAuthUrl/token',
      queryParameters: {
        'client_id': clientId,
        'client_secret': secret,
        'grant_type': 'client_credentials',
      },
    );

    return readReply(() => data['access_token'] as String);
  }

  /// Validates [token] with Twitch.
  ///
  /// Returns token info (scopes + optional `user_id`) when valid, or `null`
  /// when invalid/expired. App-access tokens may omit `user_id` and return an
  /// empty scope list.
  Future<TwitchTokenInfo?> validateToken({required String token}) async {
    try {
      final data = await get<JsonMap>(
        '$twitchOAuthUrl/validate',
        headers: {'Authorization': 'Bearer $token'},
      );
      final scopes = data['scopes'];
      final scopeList = scopes is List
          ? scopes.map((scope) => scope.toString()).toList()
          : const <String>[];
      final userId = data['user_id']?.toString();
      return TwitchTokenInfo(
        scopes: scopeList,
        userId: userId == null || userId.isEmpty ? null : userId,
      );
    } on UnauthorizedException {
      // 401 -> token is invalid/expired (propagated from interceptor for validate requests)
      return null;
    } on ApiException catch (e) {
      // Network/timeout/server errors -> treat as indeterminate, not invalid
      debugPrint('Token validation indeterminate: $e');
      rethrow;
    }
  }

  /// Returns a [StreamsTwitch] object that contains the top 20 streams and a cursor for further requests.
  Future<StreamsTwitch> getTopStreams({String? cursor}) async {
    final data = await get<JsonMap>(
      '/streams',
      queryParameters: cursor != null ? {'after': cursor} : null,
    );

    return readReply(() => StreamsTwitch.fromJson(data));
  }

  /// Returns a [StreamsTwitch] object that contains the given user ID's top 20 followed streams and a cursor for further requests.
  Future<StreamsTwitch> getFollowedStreams({
    required String id,
    String? cursor,
  }) async {
    final queryParams = {'user_id': id};
    if (cursor != null) queryParams['after'] = cursor;

    final data = await get<JsonMap>(
      '/streams/followed',
      queryParameters: queryParams,
    );

    return readReply(() => StreamsTwitch.fromJson(data));
  }

  /// Returns a [FollowedChannels] object containing all followed channels (including offline ones) for the given user ID.
  Future<FollowedChannels> getFollowedChannels({
    required String userId,
    String? cursor,
  }) async {
    final queryParams = {'user_id': userId, 'first': '20'};
    if (cursor != null) queryParams['after'] = cursor;

    final data = await get<JsonMap>(
      '/channels/followed',
      queryParameters: queryParams,
    );

    return readReply(() => FollowedChannels.fromJson(data));
  }

  /// Returns a [StreamsTwitch] object that contains the list of streams under the given game/category ID.
  Future<StreamsTwitch> getStreamsUnderCategory({
    required String gameId,
    String? cursor,
  }) async {
    final queryParams = {'game_id': gameId};
    if (cursor != null) queryParams['after'] = cursor;

    final data = await get<JsonMap>('/streams', queryParameters: queryParams);

    return readReply(() => StreamsTwitch.fromJson(data));
  }

  /// Returns a [StreamTwitch] object containing the stream info associated with the given [userLogin].
  Future<StreamTwitch> getStream({required String userLogin}) async {
    final data = await get<JsonMap>(
      '/streams',
      queryParameters: {'user_login': userLogin},
    );

    return readReply(() {
      final streamData = data['data'] as JsonList;
      if (streamData.isNotEmpty) {
        return StreamTwitch.fromJson(streamData.first);
      } else {
        throw ApiException('$userLogin is offline', 404);
      }
    });
  }

  /// Returns the live streams of the channels with these [userIds], most watched
  /// first.
  Future<StreamsTwitch> getStreamsByIds({required List<String> userIds}) async {
    // Without ids Twitch would answer with the most watched streams instead.
    if (userIds.isEmpty) return const StreamsTwitch([], {});

    final pages = await Future.wait([
      for (final ids in userIds.slices(_maxIdsPerRequest))
        // Create query string manually for multiple user_id parameters
        get<JsonMap>(
          '/streams?${ids.map((id) => 'user_id=$id').join('&')}&first=100',
        ).then((data) => readReply(() => StreamsTwitch.fromJson(data))),
    ]);
    if (pages.length == 1) return pages.single;

    return StreamsTwitch(
      [for (final page in pages) ...page.data]
        ..sort((a, b) => b.viewerCount.compareTo(a.viewerCount)),
      const {},
    );
  }

  /// Returns a [UserTwitch] object containing the user info associated with the given [userLogin].
  Future<UserTwitch> getUser({String? userLogin, String? id}) async {
    final queryParams = <String, String>{};
    if (id != null) {
      queryParams['id'] = id;
    } else if (userLogin != null) {
      queryParams['login'] = userLogin;
    }

    final data = await get<JsonMap>('/users', queryParameters: queryParams);

    return _readUser(data);
  }

  /// Returns the people with these [userLogins] or [ids], up to 100. Someone who
  /// doesn't exist is left out.
  Future<List<UserTwitch>> getUsers({
    List<String> userLogins = const [],
    List<String> ids = const [],
  }) async {
    final data = await get<JsonMap>(
      '/users',
      queryParameters: {
        if (userLogins.isNotEmpty)
          'login': userLogins.length == 1 ? userLogins.single : userLogins,
        if (ids.isNotEmpty) 'id': ids.length == 1 ? ids.single : ids,
      },
    );

    return readReply(
      () => [
        for (final user in data['data'] as JsonList) UserTwitch.fromJson(user),
      ],
    );
  }

  /// Returns a [Channel] object containing a channels's info associated with the given [userId].
  Future<Channel> getChannel({required String userId}) async {
    final data = await get<JsonMap>(
      '/channels',
      queryParameters: {'broadcaster_id': userId},
    );

    return readReply(() {
      final channelData = data['data'] as JsonList;
      if (channelData.isNotEmpty) {
        return Channel.fromJson(channelData.first);
      } else {
        throw ApiException('Channel does not exist', 404);
      }
    });
  }

  /// Returns a list of [ChannelQuery] objects closest matching the given [query].
  Future<List<ChannelQuery>> searchChannels({required String query}) async {
    final data = await get<JsonMap>(
      '/search/channels',
      queryParameters: {'first': '8', 'query': query},
    );

    return readReply(() {
      final channelData = data['data'] as JsonList;
      return channelData.map((e) => ChannelQuery.fromJson(e)).toList();
    });
  }

  /// Returns a [CategoriesTwitch] object containing the next top 20 categories/games and a cursor for further requests.
  Future<CategoriesTwitch> getTopCategories({String? cursor}) async {
    final data = await get<JsonMap>(
      '/games/top',
      queryParameters: cursor != null ? {'after': cursor} : null,
    );

    return readReply(() => CategoriesTwitch.fromJson(data));
  }

  /// Returns a [CategoriesTwitch] object containing the category info corresponding to the provided [gameId].
  Future<CategoriesTwitch> getCategory({required String gameId}) async {
    final data = await get<JsonMap>('/games', queryParameters: {'id': gameId});

    return readReply(() => CategoriesTwitch.fromJson(data));
  }

  /// Returns a [CategoriesTwitch] containing up to 20 categories/games closest matching the [query] and a cursor for further requests.
  Future<CategoriesTwitch> searchCategories({
    required String query,
    String? cursor,
  }) async {
    final queryParams = {'first': '8', 'query': query};
    if (cursor != null) queryParams['after'] = cursor;

    final data = await get<JsonMap>(
      '/search/categories',
      queryParameters: queryParams,
    );

    return readReply(() => CategoriesTwitch.fromJson(data));
  }

  /// Returns the sub count associated with the given [userId].
  Future<int> getSubscriberCount({required String userId}) async {
    final data = await get<JsonMap>(
      '/subscriptions',
      queryParameters: {'broadcaster_id': userId},
    );

    return readReply(() => data['total'] as int);
  }

  /// Returns a user's list of blocked users given their id.
  ///
  /// A long list takes a while. Once [isStillWanted] says no, like after
  /// signing out, no more pages are asked for.
  Future<List<UserBlockedTwitch>> getUserBlockedList({
    required String id,
    bool Function()? isStillWanted,
  }) async {
    final blocked = <UserBlockedTwitch>[];
    String? cursor;
    while (true) {
      final (page, next) = await _askForPage(
        cursor,
        (cursor) => _getBlockedPage(id: id, cursor: cursor),
      );
      blocked.addAll(page);
      if (page.isEmpty || next == null) return blocked;

      cursor = next;
      // Wait a bit (150 milliseconds) before asking for the next page.
      // This will prevent going over the rate limit to due a massive blocked users list.
      //
      // With the Twitch API, we can make up to 800 requests per minute.
      // Waiting 150 milliseconds between requests will cap the rate here at 400 requests per minute.
      await Future.delayed(const Duration(milliseconds: 150));
      if (isStillWanted?.call() == false) return blocked;
    }
  }

  /// One page of the block list and the cursor of the next one.
  Future<(List<UserBlockedTwitch>, String?)> _getBlockedPage({
    required String id,
    required String? cursor,
  }) async {
    final data = await get<JsonMap>(
      '/users/blocks',
      queryParameters: {'first': '100', 'broadcaster_id': id, 'after': ?cursor},
    );
    return readReply(
      () => (
        (data['data'] as JsonList)
            .map((e) => UserBlockedTwitch.fromJson(e))
            .toList(),
        data['pagination']['cursor'] as String?,
      ),
    );
  }

  /// Gets the page at [cursor] of a list with [ask]. A page after the first is
  /// asked for again when it fails, so one hiccup doesn't lose a long list. If
  /// it keeps failing the whole list fails, since part of it would look as if
  /// the rest was gone.
  Future<T> _askForPage<T>(
    String? cursor,
    Future<T> Function(String? cursor) ask,
  ) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await ask(cursor);
      } on UnauthorizedException {
        rethrow;
      } on ApiException {
        if (cursor == null || attempt == 3) rethrow;
        // 1, 2 and 4 seconds.
        await Future.delayed(Duration(seconds: 1 << attempt));
      }
    }
  }

  // Blocks the user with the given ID and returns true on success or false on failure.
  Future<bool> blockUser({required String userId}) async {
    try {
      await put<dynamic>(
        '/users/blocks',
        queryParameters: {'target_user_id': userId},
      );
      return true; // If no exception, operation succeeded
    } on ApiException {
      return false;
    }
  }

  // Unblocks the user with the given ID and returns true on success or false on failure.
  Future<bool> unblockUser({required String userId}) async {
    try {
      await delete<dynamic>(
        '/users/blocks',
        queryParameters: {'target_user_id': userId},
      );
      return true; // If no exception, operation succeeded
    } on ApiException {
      return false;
    }
  }

  Future<SharedChatSession?> getSharedChatSession({
    required String broadcasterId,
  }) async {
    final data = await get<JsonMap>(
      '/shared_chat/session',
      queryParameters: {'broadcaster_id': broadcasterId},
    );

    return readReply(() {
      final sessionData = data['data'] as JsonList;
      if (sessionData.isEmpty) {
        return null;
      }

      return SharedChatSession.fromJson(sessionData.first);
    });
  }

  /// Gets the color used for the user's name in chat.
  /// [userId] - The ID of the user whose chat color to get
  /// Returns the color as a hex string or empty string if no color is set.
  Future<String> getUserChatColor({required String userId}) async {
    try {
      final data = await get<JsonMap>(
        '/chat/color',
        queryParameters: {'user_id': userId},
      );

      return readReply<String>(() {
        final users = data['data'] as JsonList;
        if (users.isEmpty) return '';
        final user = users.first as JsonMap;
        return user['color'] as String? ?? '';
      });
    } on ApiException {
      return '';
    }
  }

  /// Updates the color used for the user's name in chat.
  /// [userId] - The ID of the user whose chat color to update
  /// [color] - The color to use. Can be a named color (blue, blue_violet, etc.) or hex code for Turbo/Prime users
  /// Returns true on success or false on failure.
  Future<bool> updateUserChatColor({
    required String userId,
    required String color,
  }) async {
    try {
      await put<dynamic>(
        '/chat/color',
        queryParameters: {'user_id': userId, 'color': color},
      );
      return true; // If no exception, operation succeeded
    } on ApiException catch (e) {
      // Log the specific error for debugging
      debugPrint('Failed to update chat color: $e');
      return false;
    }
  }

  // Gets recent messages from a third-party service.
  Future<JsonList> getRecentMessages({required String userLogin}) async {
    // Use custom base URL for third-party service
    final data = await get<JsonMap>(
      '$recentMessagesUrl/recent-messages/$userLogin',
    );

    return readReply(() => data['messages'] as JsonList);
  }

  /// Returns a list of broadcaster IDs for channels the authenticated user
  /// moderates, following pagination so moderators of more than one page of
  /// channels aren't silently truncated at the first 100.
  ///
  /// [onPage] gets each page as it comes in, since a later one can still fail.
  Future<List<String>> getModeratedChannels({
    required String id,
    String? cursor,
    void Function(List<String> page)? onPage,
  }) async {
    // Default page size is 20; request the max to keep the request count low.
    final data = await get<JsonMap>(
      '/moderation/channels',
      queryParameters: {'user_id': id, 'first': '100', 'after': ?cursor},
    );

    final (result, paginationCursor) = readReply(
      () => (
        (data['data'] as JsonList)
            .map((channel) => (channel as JsonMap)['broadcaster_id'])
            .whereType<String>()
            .toList(),
        data['pagination']['cursor'] as String?,
      ),
    );

    onPage?.call([...result]);

    if (paginationCursor != null && result.isNotEmpty) {
      // Throttle between pages to stay under Twitch's rate limit, matching
      // getUserBlockedList above.
      await Future.delayed(const Duration(milliseconds: 150));
      result.addAll(
        await getModeratedChannels(
          id: id,
          cursor: paginationCursor,
          onPage: onPage,
        ),
      );
    }

    return result;
  }

  /// Deletes a specific chat message.
  Future<bool> deleteChatMessage({
    required String broadcasterId,
    required String moderatorId,
    required String messageId,
  }) async {
    // Let ApiException propagate so the caller can surface Twitch's reason
    // (e.g. you can't delete the broadcaster's or another moderator's message)
    // instead of a generic failure.
    await delete<dynamic>(
      '/moderation/chat',
      queryParameters: {
        'broadcaster_id': broadcasterId,
        'moderator_id': moderatorId,
        'message_id': messageId,
      },
    );
    return true;
  }

  /// Bans or times out a user from a channel.
  ///
  /// The optional `duration` in seconds will timeout the user. If omitted, the user is banned.
  /// The optional `reason` will be displayed to the banned user and other moderators.
  Future<bool> banUser({
    required String broadcasterId,
    required String moderatorId,
    required String userIdToBan,
    int? duration,
    String? reason,
  }) async {
    final requestBody = {
      'data': {
        'user_id': userIdToBan,
        'duration': ?duration,
        'reason': ?reason,
      },
    };

    // Let ApiException propagate so the caller can surface Twitch's reason
    // (e.g. the target is a moderator and can't be banned) instead of a
    // generic failure.
    final response = await post<JsonMap>(
      '/moderation/bans',
      data: requestBody,
      queryParameters: {
        'broadcaster_id': broadcasterId,
        'moderator_id': moderatorId,
      },
    );
    return readReply(() => (response['data'] as JsonList).isNotEmpty);
  }

  /// Removes a ban or timeout for a user in a channel.
  ///
  /// A timeout is a time-limited ban, so this lifts both. Lets ApiException
  /// propagate (e.g. the user isn't currently banned) so the caller can show
  /// Twitch's reason.
  Future<bool> unbanUser({
    required String broadcasterId,
    required String moderatorId,
    required String userId,
  }) async {
    await delete<dynamic>(
      '/moderation/bans',
      queryParameters: {
        'broadcaster_id': broadcasterId,
        'moderator_id': moderatorId,
        'user_id': userId,
      },
    );
    return true;
  }
}

/// Result of a successful Twitch `/oauth2/validate` call.
class TwitchTokenInfo {
  final List<String> scopes;

  /// Present for user access tokens; omitted for app access tokens.
  final String? userId;

  const TwitchTokenInfo({required this.scopes, this.userId});
}

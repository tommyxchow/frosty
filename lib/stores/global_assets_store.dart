import 'dart:async' hide TimeoutException;
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/apis/bttv_api.dart';
import 'package:frosty/apis/ffz_api.dart';
import 'package:frosty/apis/seventv_api.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/models/badges.dart';
import 'package:frosty/models/emotes.dart';
import 'package:mobx/mobx.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'global_assets_store.g.dart';

/// Singleton-like store for caching global emotes and badges.
/// Provided at app root level via Provider, shared across all chat tabs.
class GlobalAssetsStore = GlobalAssetsStoreBase with _$GlobalAssetsStore;

abstract class GlobalAssetsStoreBase with Store {
  final TwitchApi twitchApi;
  final BTTVApi bttvApi;
  final FFZApi ffzApi;
  final SevenTVApi sevenTVApi;

  GlobalAssetsStoreBase({
    required this.twitchApi,
    required this.bttvApi,
    required this.ffzApi,
    required this.sevenTVApi,
    this.now = DateTime.now,
  });

  /// Tells the time. A test passes the clock it moves.
  final DateTime Function() now;

  // ============= Loading State =============

  /// Whether global assets have been loaded at least once.
  @readonly
  var _isLoaded = false;

  /// Whether global assets are currently being fetched.
  @readonly
  var _isLoading = false;

  /// The request behind each list that is loading or loaded. A failed one is
  /// removed, so the next chat asks that service again.
  final _requests = <_GlobalList, Future<void>>{};

  /// The lists whose failure was reported. Once each is enough, since a service
  /// that is down is asked again and again.
  final _reported = <_GlobalList>{};

  // ============= Global Emotes =============

  /// Global Twitch emotes.
  @readonly
  var _twitchGlobalEmotes = <Emote>[];

  /// Global 7TV emotes.
  @readonly
  var _sevenTVGlobalEmotes = <Emote>[];

  /// Global BTTV emotes.
  @readonly
  var _bttvGlobalEmotes = <Emote>[];

  /// Global FFZ emotes.
  @readonly
  var _ffzGlobalEmotes = <Emote>[];

  // ============= Global Badges =============

  /// Global Twitch badges (badge key -> ChatBadge).
  @readonly
  var _twitchGlobalBadges = <String, ChatBadge>{};

  /// BTTV badges (providerId -> ChatBadge).
  @readonly
  var _bttvBadges = <String, ChatBadge>{};

  /// FFZ badges (userId to list of ChatBadge).
  @readonly
  var _ffzBadges = <String, List<ChatBadge>>{};

  // ============= The Person's Emotes =============

  /// Every Twitch emote someone may use in all chats, and who that is.
  @observable
  ({String userId, List<Emote> emotes})? _userEmotes;

  /// The request behind [_userEmotes] that is loading or loaded, and when it
  /// was sent.
  ({String userId, DateTime sentAt, Future<void> done})? _userEmotesRequest;

  // ============= Recent Emotes =============

  /// The emotes the user picked last, newest first. All chats share this list,
  /// since it is saved as one.
  final recentEmotes = ObservableList<Emote>();

  var _hasLoadedRecentEmotes = false;

  // ============= Computed Properties =============

  /// All global emotes combined into a single map (name -> Emote).
  @computed
  Map<String, Emote> get globalEmoteMap {
    final result = <String, Emote>{};
    for (final emote in _twitchGlobalEmotes) {
      result[emote.name] = emote;
    }
    for (final emote in _sevenTVGlobalEmotes) {
      result[emote.name] = emote;
    }
    for (final emote in _bttvGlobalEmotes) {
      result[emote.name] = emote;
    }
    for (final emote in _ffzGlobalEmotes) {
      result[emote.name] = emote;
    }
    return result;
  }

  // ============= Methods =============

  /// Fills [recentEmotes] with the saved ones and saves every change from then
  /// on. Safe to call multiple times.
  @action
  Future<void> loadRecentEmotes() async {
    final prefs = await SharedPreferences.getInstance();
    if (_hasLoadedRecentEmotes) return;
    _hasLoadedRecentEmotes = true;

    for (final json in prefs.getStringList('recent_emotes') ?? const []) {
      final Emote saved;
      try {
        saved = Emote.fromJson(jsonDecode(json));
      } catch (error) {
        debugPrint('Skipped an unreadable recent emote: $error');
        continue;
      }
      // One picked before this loaded is already at the front.
      if (!recentEmotes.any(
        (emote) => emote.name == saved.name && emote.type == saved.type,
      )) {
        recentEmotes.add(saved);
      }
    }

    autorun((_) {
      if (recentEmotes.length > 48) {
        recentEmotes.removeRange(48, recentEmotes.length);
      }
      prefs.setStringList(
        'recent_emotes',
        recentEmotes.map((emote) => jsonEncode(emote)).toList(),
      );
    });
  }

  /// Loads the lists that are on and aren't there yet, and drops the ones that
  /// are off. Safe to call multiple times.
  @action
  Future<void> ensureLoaded({
    bool showTwitchEmotes = true,
    bool showTwitchBadges = true,
    bool show7TVEmotes = true,
    bool showBTTVEmotes = true,
    bool showBTTVBadges = true,
    bool showFFZEmotes = true,
    bool showFFZBadges = true,
  }) async {
    final loading = Future.wait([
      _load(
        _GlobalList.twitchEmotes,
        isOn: showTwitchEmotes,
        ask: twitchApi.getEmotesGlobal,
        show: (emotes) => _twitchGlobalEmotes = emotes,
        nothing: const <Emote>[],
      ),
      _load(
        _GlobalList.sevenTVEmotes,
        isOn: show7TVEmotes,
        ask: sevenTVApi.getEmotesGlobal,
        show: (emotes) => _sevenTVGlobalEmotes = emotes,
        nothing: const <Emote>[],
      ),
      _load(
        _GlobalList.bttvEmotes,
        isOn: showBTTVEmotes,
        ask: bttvApi.getEmotesGlobal,
        show: (emotes) => _bttvGlobalEmotes = emotes,
        nothing: const <Emote>[],
      ),
      _load(
        _GlobalList.ffzEmotes,
        isOn: showFFZEmotes,
        ask: ffzApi.getEmotesGlobal,
        show: (emotes) => _ffzGlobalEmotes = emotes,
        nothing: const <Emote>[],
      ),
      _load(
        _GlobalList.twitchBadges,
        isOn: showTwitchBadges,
        ask: twitchApi.getBadgesGlobal,
        show: (badges) => _twitchGlobalBadges = badges,
        nothing: const <String, ChatBadge>{},
      ),
      _load(
        _GlobalList.bttvBadges,
        isOn: showBTTVBadges,
        ask: bttvApi.getBadges,
        show: (badges) => _bttvBadges = badges,
        nothing: const <String, ChatBadge>{},
      ),
      _load(
        _GlobalList.ffzBadges,
        isOn: showFFZBadges,
        ask: ffzApi.getBadges,
        show: (badges) => _ffzBadges = badges,
        nothing: const <String, List<ChatBadge>>{},
      ),
    ]);

    if (!_isLoaded) _isLoading = true;
    await loading;
    _isLoading = false;
    _isLoaded = true;
  }

  /// Force refresh global assets (e.g., when settings change).
  @action
  Future<void> refresh({
    bool showTwitchEmotes = true,
    bool showTwitchBadges = true,
    bool show7TVEmotes = true,
    bool showBTTVEmotes = true,
    bool showBTTVBadges = true,
    bool showFFZEmotes = true,
    bool showFFZBadges = true,
  }) async {
    _isLoaded = false;
    _requests.clear();
    await ensureLoaded(
      showTwitchEmotes: showTwitchEmotes,
      showTwitchBadges: showTwitchBadges,
      show7TVEmotes: show7TVEmotes,
      showBTTVEmotes: showBTTVEmotes,
      showBTTVBadges: showBTTVBadges,
      showFFZEmotes: showFFZEmotes,
      showFFZBadges: showFFZBadges,
    );
  }

  /// The names of the channels behind the emotes people have, by id. Every chat
  /// has the same ones, so one looking them up is enough.
  final emoteOwnerNames = ObservableMap<String, String>();

  /// Every Twitch emote [userId] may use in all chats, as far as they loaded.
  List<Emote> userEmotesOf(String? userId) => _userEmotes?.userId == userId
      ? _userEmotes?.emotes ?? const []
      : const [];

  /// Loads what [userEmotesOf] gives. It can take dozens of requests, so all
  /// chats share it, and it is asked for again after an hour or with [force].
  ///
  /// What was there stays when this fails, and without anything there the part
  /// that did load shows. Never fails.
  Future<void> loadUserEmotes({
    required String userId,
    required bool Function() isStillWanted,
    bool force = false,
  }) {
    final earlier = _userEmotesRequest;
    if (!force &&
        earlier?.userId == userId &&
        now().difference(earlier!.sentAt) < const Duration(hours: 1)) {
      return earlier.done;
    }

    late final ({String userId, DateTime sentAt, Future<void> done}) request;
    bool isLatest() =>
        identical(_userEmotesRequest, request) && isStillWanted();
    void show(List<Emote> emotes) =>
        runInAction(() => _userEmotes = (userId: userId, emotes: emotes));

    // The next chat asks again.
    void forget() {
      if (identical(_userEmotesRequest, request)) _userEmotesRequest = null;
    }

    Future<void> load() async {
      final loaded = <Emote>[];
      try {
        await twitchApi.getUserEmotes(
          userId: userId,
          onPage: loaded.addAll,
          isStillWanted: isLatest,
        );
      } catch (error) {
        debugPrint("Loading the person's emotes failed: $error");
        if (isLatest() && userEmotesOf(userId).isEmpty) show(loaded);
        return forget();
      }
      if (!isLatest()) return forget();

      final earlier = userEmotesOf(userId);
      final forFollowers = {
        for (final emote in loaded)
          if (emote.type == EmoteType.twitchSub)
            // Some are Twitch's own.
            if (emote.ownerId case final channelId?
                when !const {'', 'twitch'}.contains(channelId))
              channelId: earlier.where(
                (it) =>
                    it.type == EmoteType.twitchFollower &&
                    it.ownerId == channelId,
              ),
      };
      void showAll() => show([...loaded, ...forFollowers.values.flattened]);
      showAll();

      // Nobody waits for these, since there is one request for each channel.
      unawaited(
        _loadSubscribedFollowerEmotes(forFollowers, userId, isLatest).then((
          isWhole,
        ) {
          if (isLatest()) showAll();
          if (!isWhole) forget();
        }),
      );
    }

    final done = load();
    request = (userId: userId, sentAt: now(), done: done);
    _userEmotesRequest = request;
    return done;
  }

  /// Fills [emotes], by channel, with what each has for its followers. A
  /// subscriber can use those in all chats, but Twitch only lists them when
  /// asked about that one channel. A channel that fails keeps what it had.
  ///
  /// Says whether every channel answered.
  Future<bool> _loadSubscribedFollowerEmotes(
    Map<String, Iterable<Emote>> emotes,
    String userId,
    bool Function() isStillWanted,
  ) async {
    var isWhole = true;
    for (final channelId in emotes.keys) {
      // Slow enough for the rate limit, like the pages before it.
      await Future.delayed(const Duration(milliseconds: 150));
      if (!isStillWanted()) return false;
      try {
        emotes[channelId] = await twitchApi.getFollowerEmotes(
          userId: userId,
          channelId: channelId,
        );
      } catch (error) {
        debugPrint("Loading a channel's follower emotes failed: $error");
        switch (error) {
          // A channel that is gone won't have any later either.
          case BadRequestException() || NotFoundException():
            continue;
          // The others would fail the same way.
          case NetworkException() ||
              TimeoutException() ||
              UnauthorizedException():
            return false;
          default:
            isWhole = false;
        }
      }
    }
    return isWhole;
  }

  /// Hands [list] to [show] once it is there, or [nothing] when it is off or
  /// can't be loaded. Never fails.
  Future<void> _load<T>(
    _GlobalList list, {
    required bool isOn,
    required Future<T> Function() ask,
    required void Function(T) show,
    required T nothing,
  }) {
    if (!isOn) {
      _requests.remove(list);
      show(nothing);
      return Future.value();
    }

    late final Future<void> request;
    // An answer that comes after the list was turned off, or asked for again,
    // no longer counts.
    bool isLatest() => identical(_requests[list], request);

    return _requests[list] ??= request = ask().then<void>(
      (value) {
        if (isLatest()) runInAction(() => show(value));
      },
      onError: (Object error, StackTrace stack) {
        if (isLatest()) {
          _requests.remove(list);
          runInAction(() => show(nothing));
        }
        debugPrint('GlobalAssetsStore error: $error');
        if (_reported.add(list)) {
          FirebaseCrashlytics.instance.recordError(
            error,
            stack,
            reason: 'Global asset fetch failed',
          );
        }
      },
    );
  }
}

enum _GlobalList {
  twitchEmotes,
  sevenTVEmotes,
  bttvEmotes,
  ffzEmotes,
  twitchBadges,
  bttvBadges,
  ffzBadges,
}

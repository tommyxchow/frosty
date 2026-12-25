import 'package:flutter/foundation.dart';
import 'package:frosty/apis/bttv_api.dart';
import 'package:frosty/apis/ffz_api.dart';
import 'package:frosty/apis/seventv_api.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/models/badges.dart';
import 'package:frosty/models/emotes.dart';
import 'package:frosty/models/shared_chat_session.dart';
import 'package:frosty/models/user.dart';
import 'package:frosty/stores/global_assets_store.dart';
import 'package:mobx/mobx.dart';

part 'chat_assets_store.g.dart';

class ChatAssetsStore = ChatAssetsStoreBase with _$ChatAssetsStore;

abstract class ChatAssetsStoreBase with Store {
  final TwitchApi twitchApi;
  final BTTVApi bttvApi;
  final FFZApi ffzApi;
  final SevenTVApi sevenTVApi;
  final GlobalAssetsStore globalAssetsStore;

  /// Contains any custom FFZ mod and vip badges for the channel.
  RoomFFZ? ffzRoomInfo;

  String? sevenTvEmoteSetId;

  /// Tracks shared chat participant channels that we've already loaded assets for.
  final Set<String> _loadedSharedChannelIds = <String>{};

  /// Optional: Track 7TV set ids for shared chat participants (keyed by broadcaster id).
  final sharedSevenTvSetIds = ObservableMap<String, String>();

  final channelIdToUserTwitch = ObservableMap<String, UserTwitch>();

  @computed
  List<Emote> get bttvEmotes =>
      emoteToObject.values.where((emote) => isBTTV(emote)).toList();

  @computed
  List<Emote> get ffzEmotes =>
      emoteToObject.values.where((emote) => isFFZ(emote)).toList();

  @computed
  List<Emote> get sevenTVEmotes =>
      emoteToObject.values.where((emote) => is7TV(emote)).toList();

  /// The emotes the user picked last (from global store).
  ObservableList<Emote> get recentEmotes => globalAssetsStore.recentEmotes;

  /// Channel-specific emotes only (not global).
  @readonly
  var _channelEmoteToObject = ObservableMap<String, Emote>();

  /// Channel-specific Twitch badges (overrides globals).
  @readonly
  var _channelTwitchBadges = <String, ChatBadge>{};

  /// Combined emotes: global + channel. Channel emotes take precedence.
  @computed
  Map<String, Emote> get emoteToObject {
    final combined = Map<String, Emote>.from(globalAssetsStore.globalEmoteMap);
    combined.addAll(_channelEmoteToObject);
    return combined;
  }

  /// Combined Twitch badges: global + channel. Channel badges take precedence.
  @computed
  Map<String, ChatBadge> get twitchBadgesToObject {
    final combined = Map<String, ChatBadge>.from(
      globalAssetsStore.twitchGlobalBadges,
    );
    combined.addAll(_channelTwitchBadges);
    return combined;
  }

  /// The channel's own Twitch emotes, or null until they load.
  @observable
  List<Emote>? _channelTwitchEmotes;

  /// The user's Twitch emote sets by id, in the order Twitch lists them.
  @observable
  var _userEmoteSets = <String, _UserEmoteSet>{};

  /// The names of the channels behind the user's emotes, by user id.
  final _emoteOwnerNames = <String, Future<String>>{};

  /// The emotes that are "owned" and may be used by the current user.
  @computed
  Map<String, Emote> get userEmoteToObject => {
    for (final set in _userEmoteSets.values)
      for (final emote in set.emotes) emote.name: emote,
  };

  /// The Twitch emote types mapped to their emotes (i.e., global, specific channels, unlocked).
  @computed
  Map<String, List<Emote>> get userEmoteSectionToEmotes {
    final sections = <String, List<Emote>>{
      'Channel Emotes': ?_channelTwitchEmotes,
    };
    for (final (:title, :emotes) in _userEmoteSets.values) {
      sections[title] = [...?sections[title], ...emotes];
    }
    return sections;
  }

  /// The map of user IDs to their FFZ badges (from global store).
  Map<String, List<ChatBadge>> get userToFFZBadges =>
      globalAssetsStore.ffzBadges;

  /// The map of user IDs to their 7TV badges.
  @readonly
  var _userTo7TVBadges = <String, List<ChatBadge>>{};

  /// The map of user IDs to their BTTV badge (from global store).
  Map<String, ChatBadge> get userToBTTVBadges => globalAssetsStore.bttvBadges;

  /// Whether or not the emote menu is visible.
  @observable
  var showEmoteMenu = false;

  bool isBTTV(Emote emote) {
    return emote.type == EmoteType.bttvChannel ||
        emote.type == EmoteType.bttvGlobal ||
        emote.type == EmoteType.bttvShared;
  }

  bool isFFZ(Emote emote) {
    return emote.type == EmoteType.ffzChannel ||
        emote.type == EmoteType.ffzGlobal;
  }

  bool is7TV(Emote emote) {
    return emote.type == EmoteType.sevenTVChannel ||
        emote.type == EmoteType.sevenTVGlobal;
  }

  ChatAssetsStoreBase({
    required this.twitchApi,
    required this.bttvApi,
    required this.ffzApi,
    required this.sevenTVApi,
    required this.globalAssetsStore,
  });

  Future<void> init() => globalAssetsStore.loadRecentEmotes();

  /// Fetches channel-specific assets (badges and emotes).
  /// Global assets are loaded via [globalAssetsStore] and combined automatically.
  @action
  Future<void> assetsFuture({
    required String channelId,
    required Map<String, String> headers,
    required Function onEmoteError,
    required Function onBadgeError,
    bool showTwitchEmotes = true,
    bool showTwitchBadges = true,
    bool show7TVEmotes = true,
    bool showBTTVEmotes = true,
    bool showBTTVBadges = true,
    bool showFFZEmotes = true,
    bool showFFZBadges = true,
  }) async {
    // Fetch global (cached) and channel-specific assets in parallel
    await Future.wait([
      // Global assets (cached across all tabs - only fetches once)
      globalAssetsStore.ensureLoaded(
        showTwitchEmotes: showTwitchEmotes,
        showTwitchBadges: showTwitchBadges,
        show7TVEmotes: show7TVEmotes,
        showBTTVEmotes: showBTTVEmotes,
        showBTTVBadges: showBTTVBadges,
        showFFZEmotes: showFFZEmotes,
        showFFZBadges: showFFZBadges,
      ),
      // Channel-specific emotes
      Future.wait([
            if (showTwitchEmotes)
              twitchApi
                  .getEmotesChannel(id: channelId)
                  .then((emotes) => _channelTwitchEmotes = emotes)
                  .catchError(onEmoteError),
            if (show7TVEmotes)
              sevenTVApi
                  .getEmotesChannel(id: channelId)
                  .then((data) {
                    final (setId, emotes) = data;
                    sevenTvEmoteSetId = setId;
                    return emotes;
                  })
                  .catchError(onEmoteError),
            if (showBTTVEmotes)
              bttvApi.getEmotesChannel(id: channelId).catchError(onEmoteError),
            if (showFFZEmotes)
              ffzApi
                  .getRoomInfo(id: channelId)
                  .then((ffzRoom) {
                    final (roomInfo, emotes) = ffzRoom;
                    ffzRoomInfo = roomInfo;
                    return emotes;
                  })
                  .catchError(onEmoteError),
          ])
          .then((assets) => assets.expand((list) => list))
          .then(
            (emotes) => _channelEmoteToObject = <String, Emote>{
              for (final emote in emotes) emote.name: emote,
            }.asObservable(),
          ),
      // Channel badges (Twitch only - FFZ/BTTV badges are global)
      if (showTwitchBadges)
        twitchApi
            .getBadgesChannel(id: channelId)
            .then((badges) => _channelTwitchBadges = badges)
            .catchError(onBadgeError),
    ]);
  }

  /// Fetch and merge assets for all participants in a shared chat session.
  /// Safe to call multiple times; only new participant channels will be fetched.
  @action
  Future<void> fetchSharedChatAssets({
    required String channelId,
    required Map<String, String> headers,
    required Function onEmoteError,
    required Function onBadgeError,
    bool showTwitchEmotes = true,
    bool showTwitchBadges = true,
    bool show7TVEmotes = true,
    bool showBTTVEmotes = true,
    bool showFFZEmotes = true,
    bool showFFZBadges = true,
    bool force = false,
  }) async {
    if (force) {
      _loadedSharedChannelIds.clear();
      sharedSevenTvSetIds.clear();
    }

    final newParticipantIds = await populateSharedChatParticipants(
      channelId: channelId,
      onBadgeError: onBadgeError,
    );

    if (newParticipantIds.isEmpty) return;

    // Fetch emotes and badges for all new participants in parallel.
    final futures = <Future<void>>[];

    // Add emote futures for each participant.
    futures.addAll(
      newParticipantIds.map(
        (id) =>
            _fetchEmotesForChannel(
              id,
              onEmoteError: onEmoteError,
              showTwitchEmotes: showTwitchEmotes,
              show7TVEmotes: show7TVEmotes,
              showBTTVEmotes: showBTTVEmotes,
              showFFZEmotes: showFFZEmotes,
            ).then((emotes) {
              for (final emote in emotes) {
                _channelEmoteToObject[emote.name] = emote;
              }
            }),
      ),
    );

    // Add badge futures for each participant.
    if (showTwitchBadges) {
      futures.addAll(
        newParticipantIds.map(
          (id) => _fetchBadgesForChannel(id, onBadgeError: onBadgeError),
        ),
      );
    }

    await Future.wait(futures);
  }

  /// Whether any shared chat participant assets have been merged in.
  bool get hasLoadedSharedChatAssets => _loadedSharedChannelIds.isNotEmpty;

  /// Clears tracking of merged shared chat participant assets so that leaving
  /// and later re-entering a shared chat session re-fetches cleanly. The caller
  /// must re-fetch this channel's own assets afterwards (which replaces the
  /// merged emote/badge maps). Must run within a MobX action.
  void resetSharedChatAssets() {
    _loadedSharedChannelIds.clear();
    sharedSevenTvSetIds.clear();
  }

  /// Load and cache shared chat participants for a broadcaster.
  /// Returns the list of new participant broadcaster IDs (deduped).
  @action
  Future<List<String>> populateSharedChatParticipants({
    required String channelId,
    required Function onBadgeError,
  }) async {
    SharedChatSession? sharedSession;
    try {
      sharedSession = await twitchApi.getSharedChatSession(
        broadcasterId: channelId,
      );
    } catch (e) {
      onBadgeError(e);
      return <String>[];
    }

    if (sharedSession == null) return <String>[];

    final newParticipantIds = <String>[];
    for (final participant in sharedSession.participants) {
      final id = participant.broadcasterId;
      if (_loadedSharedChannelIds.add(id)) {
        newParticipantIds.add(id);
      }
    }

    // Fetch user profiles concurrently.
    if (newParticipantIds.isNotEmpty) {
      await Future.wait(
        newParticipantIds.map((id) async {
          try {
            final user = await twitchApi.getUser(id: id);
            channelIdToUserTwitch[id] = user;
          } catch (e) {
            onBadgeError(e);
          }
        }),
      );
    }

    return newParticipantIds;
  }

  Future<List<Emote>> _fetchEmotesForChannel(
    String id, {
    required Function onEmoteError,
    bool showTwitchEmotes = true,
    bool show7TVEmotes = true,
    bool showBTTVEmotes = true,
    bool showFFZEmotes = true,
  }) async {
    final futures = <Future<List<Emote>>>[];

    if (showTwitchEmotes) {
      futures.add(twitchApi.getEmotesChannel(id: id).catchError(onEmoteError));
    }
    if (show7TVEmotes) {
      futures.add(
        sevenTVApi
            .getEmotesChannel(id: id)
            .then((data) {
              final (setId, emotes) = data;
              if (setId != null) sharedSevenTvSetIds[id] = setId;
              return emotes;
            })
            .catchError(onEmoteError),
      );
    }
    if (showBTTVEmotes) {
      futures.add(bttvApi.getEmotesChannel(id: id).catchError(onEmoteError));
    }
    if (showFFZEmotes) {
      futures.add(
        ffzApi
            .getRoomInfo(id: id)
            .then((ffzRoom) {
              final (roomInfoIgnored, emotes) = ffzRoom;
              return emotes;
            })
            .catchError(onEmoteError),
      );
    }

    final lists = await Future.wait(futures);
    return lists.expand((e) => e).toList();
  }

  Future<void> _fetchBadgesForChannel(
    String id, {
    required Function onBadgeError,
  }) async {
    try {
      final badges = await twitchApi.getBadgesChannel(id: id);
      _channelTwitchBadges = {..._channelTwitchBadges, ...badges};
    } catch (e) {
      onBadgeError(e);
    }
  }

  /// Loads the emote sets the user may use. Twitch lists them on every
  /// connection, so what is there now is replaced, except for a set that fails.
  @action
  Future<void> userEmotesFuture({
    required List<String> emoteSets,
    required Map<String, String> headers,
    required Function onError,
  }) async {
    final loaded = await Future.wait(
      emoteSets.map((setId) async {
        final List<Emote> emotes;
        try {
          emotes = await twitchApi.getEmotesSets(setId: setId);
        } catch (error) {
          onError(error);
          return _userEmoteSets[setId];
        }
        if (emotes.isEmpty) return null;
        return (title: await _sectionOf(emotes.first), emotes: emotes);
      }),
    );

    _userEmoteSets = {
      for (final (index, setId) in emoteSets.indexed) setId: ?loaded[index],
    };
  }

  /// The menu section for the Twitch emote set that [emote] is in.
  Future<String> _sectionOf(Emote emote) async {
    final ownerId = emote.ownerId;
    if (emote.type == EmoteType.twitchUnlocked) return 'Unlocked Emotes';
    // Twitch owns some sets itself (e.g., the monkey set).
    if (emote.type == EmoteType.twitchGlobal || ownerId == 'twitch') {
      return 'Global Emotes';
    }

    // Each subscription tier is a set, so one channel can own several.
    if (ownerId != null) {
      try {
        return await (_emoteOwnerNames[ownerId] ??= twitchApi
            .getUser(id: ownerId)
            .then((owner) => owner.displayName));
      } catch (error) {
        // Left out, so the next connection asks again.
        _emoteOwnerNames.remove(ownerId)?.ignore();
        debugPrint('Failed to get the owner of an emote set: $error');
      }
    }
    return 'Other Emotes';
  }

  /// Adds a channel emote (e.g., from a live 7TV event).
  /// Mutates the observable `_channelEmoteToObject` so `emoteToObject` recomputes.
  @action
  void addChannelEmote(Emote emote) {
    _channelEmoteToObject[emote.name] = emote;
  }

  /// Removes a channel emote by name (e.g., from a live 7TV event).
  /// Mutates the observable `_channelEmoteToObject` so `emoteToObject` recomputes.
  @action
  void removeChannelEmote(String emoteName) {
    _channelEmoteToObject.remove(emoteName);
  }

  void dispose() {}
}

/// The emotes of one Twitch emote set, and the menu section they are in.
typedef _UserEmoteSet = ({String title, List<Emote> emotes});

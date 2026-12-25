import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:frosty/apis/base_api_client.dart';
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

  /// What the open channel adds to the global emotes and badges.
  final _own = _ChannelAssets();

  /// What the other channels of a shared chat add, by channel id.
  final _guests = ObservableMap<String, _ChannelAssets>();

  /// The questions to Twitch about who shares the chat that wait for an answer,
  /// oldest first. An answer settles the older ones too, and none are left once
  /// the chat stops being shared.
  final _guestsQuestions = <Object>[];

  /// Contains any custom FFZ mod and vip badges for the channel.
  RoomFFZ? get ffzRoomInfo => _own.ffz.value.$1;

  String? get sevenTvEmoteSetId => _own.sevenTV.value.$1;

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

  /// Combined emotes: global + channel. Channel emotes take precedence, and
  /// the open channel's win over those of the channels it shares the chat with.
  @computed
  Map<String, Emote> get emoteToObject => {
    ...globalAssetsStore.globalEmoteMap,
    ..._merge((channel) => channel.emotes),
  };

  /// Combined Twitch badges: global + channel. Channel badges take precedence,
  /// in the same order as [emoteToObject].
  @computed
  Map<String, ChatBadge> get twitchBadgesToObject => {
    ...globalAssetsStore.twitchGlobalBadges,
    ..._merge((channel) => channel.badges.value),
  };

  Map<String, T> _merge<T>(Map<String, T> Function(_ChannelAssets) pick) {
    final merged = {...pick(_own)};
    for (final guest in _guests.values) {
      pick(guest).forEach((name, value) => merged[name] ??= value);
    }
    return merged;
  }

  /// The user's Twitch emote sets by id, in the order Twitch lists them.
  @observable
  var _userEmoteSets = <String, _UserEmoteSet>{};

  /// The sets Twitch listed last.
  var _userEmoteSetIds = const <String>[];

  /// Every set that loaded since the user signed in, for when a later request
  /// for it fails. Replaced on sign-out, so late answers are ignored.
  var _knownEmoteSets = <String, _UserEmoteSet>{};

  /// The channel this chat is in, once its emotes are asked for.
  @observable
  String? _channelId;

  /// Whose emotes [_moreUserEmotes] has. Null while nobody is signed in who
  /// allowed Frosty to see them all.
  @observable
  String? _userId;

  /// What the user may use in the open channel because they follow it.
  final _followerEmotes = _Asset<List<Emote>>(const []);

  /// The user's emotes that are in none of [_userEmoteSets], like those from
  /// following, hype trains and channel points.
  @computed
  List<Emote> get _moreUserEmotes {
    final known = {
      for (final set in _userEmoteSets.values)
        for (final emote in set.emotes) emote.url,
    };
    return [
      for (final emote in [
        ..._followerEmotes.value,
        ...globalAssetsStore.userEmotesOf(_userId),
      ])
        if (known.add(emote.url)) emote,
    ];
  }

  /// The emotes that are "owned" and may be used by the current user. When two
  /// have one name, the one from an emote set wins.
  @computed
  Map<String, Emote> get userEmoteToObject {
    final emotes = {
      for (final set in _userEmoteSets.values)
        for (final emote in set.emotes) emote.name: emote,
    };
    for (final emote in _moreUserEmotes) {
      emotes[emote.name] ??= emote;
    }
    return emotes;
  }

  /// The pictures of the emotes the user may use, which tell emotes apart.
  @computed
  Set<String> get userEmoteUrls => {
    for (final set in _userEmoteSets.values)
      for (final emote in set.emotes) emote.url,
    for (final emote in _moreUserEmotes) emote.url,
  };

  /// The Twitch emote types mapped to their emotes (i.e., global, specific
  /// channels, unlocked). The open channel has all of its emotes in the first
  /// one, also those the user can't use.
  @computed
  Map<String, List<Emote>> get userEmoteSectionToEmotes {
    var ofChannel = _own.twitch.value;
    final inChannel = {
      for (final emote in ofChannel ?? const <Emote>[]) emote.url,
    };
    final others = <String, List<Emote>>{};
    void add(String title, List<Emote> emotes) {
      final channelId = _channelBehind(emotes.first);
      if (channelId == null || channelId != _channelId) {
        (others[title] ??= []).addAll(emotes);
      } else {
        ofChannel = [
          ...?ofChannel,
          for (final emote in emotes)
            if (inChannel.add(emote.url)) emote,
        ];
      }
    }

    for (final (:title, :emotes) in _userEmoteSets.values) {
      add(title, emotes);
    }
    for (final emote in _moreUserEmotes) {
      add(_sectionOf(emote), [emote]);
    }
    return {'Channel Emotes': ?ofChannel, ...others};
  }

  /// The map of user IDs to their FFZ badges (from global store).
  Map<String, List<ChatBadge>> get userToFFZBadges =>
      globalAssetsStore.ffzBadges;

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
    _channelId = channelId;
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
      _loadChannel(
        _own,
        id: channelId,
        onEmoteError: onEmoteError,
        onBadgeError: onBadgeError,
        showTwitchEmotes: showTwitchEmotes,
        showTwitchBadges: showTwitchBadges,
        show7TVEmotes: show7TVEmotes,
        showBTTVEmotes: showBTTVEmotes,
        showFFZEmotes: showFFZEmotes,
      ),
    ]);
  }

  /// Fetches the assets of the other channels in a shared chat session.
  /// Safe to call multiple times; only new channels are fetched, unless [force]
  /// asks for all of them again.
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
    final question = Object();
    _guestsQuestions.add(question);
    final SharedChatSession? session;
    try {
      session = await twitchApi.getSharedChatSession(broadcasterId: channelId);
    } catch (e) {
      _guestsQuestions.remove(question);
      onBadgeError(e);
      return;
    }
    final place = _guestsQuestions.indexOf(question);
    if (place < 0) return;
    _guestsQuestions.removeRange(0, place + 1);

    final ids = {
      for (final participant in session?.participants ?? const <Participant>[])
        participant.broadcasterId,
    };
    final guestIds = ids.difference({channelId});
    final toLoad = force ? guestIds : guestIds.difference({..._guests.keys});

    _guests.removeWhere((id, _) => !guestIds.contains(id));
    for (final id in toLoad) {
      _guests[id] ??= _ChannelAssets();
    }

    await Future.wait([
      for (final id in ids)
        if (!channelIdToUserTwitch.containsKey(id))
          _fetchProfile(id, onError: onBadgeError),
      for (final id in toLoad)
        _loadChannel(
          _guests[id]!,
          id: id,
          onEmoteError: onEmoteError,
          onBadgeError: onBadgeError,
          showTwitchEmotes: showTwitchEmotes,
          showTwitchBadges: showTwitchBadges,
          show7TVEmotes: show7TVEmotes,
          showBTTVEmotes: showBTTVEmotes,
          showFFZEmotes: showFFZEmotes,
        ),
    ]);
  }

  /// Whether any shared chat participant assets have been merged in, or may be
  /// once Twitch says who shares the chat.
  bool get hasLoadedSharedChatAssets =>
      _guests.isNotEmpty || _guestsQuestions.isNotEmpty;

  /// Drops the assets of the other channels, for when a chat stops being shared.
  /// Must run within a MobX action.
  void resetSharedChatAssets() {
    _guests.clear();
    _guestsQuestions.clear();
  }

  Future<void> _fetchProfile(String id, {required Function onError}) async {
    try {
      final user = await twitchApi.getUser(id: id);
      runInAction(() => channelIdToUserTwitch[id] = user);
    } catch (e) {
      onError(e);
    }
  }

  /// Loads what each service has for the channel with [id] into [channel]. Each
  /// one shows as soon as it is there.
  Future<void> _loadChannel(
    _ChannelAssets channel, {
    required String id,
    required Function onEmoteError,
    required Function onBadgeError,
    required bool showTwitchEmotes,
    required bool showTwitchBadges,
    required bool show7TVEmotes,
    required bool showBTTVEmotes,
    required bool showFFZEmotes,
  }) => Future.wait([
    channel.twitch.load(
      isOn: showTwitchEmotes,
      ask: () => twitchApi.getEmotesChannel(id: id),
      onError: onEmoteError,
    ),
    channel.sevenTV.load(
      isOn: show7TVEmotes,
      ask: () => sevenTVApi.getEmotesChannel(id: id),
      onError: onEmoteError,
    ),
    channel.bttv.load(
      isOn: showBTTVEmotes,
      ask: () => bttvApi.getEmotesChannel(id: id),
      onError: onEmoteError,
    ),
    channel.ffz.load(
      isOn: showFFZEmotes,
      ask: () => ffzApi.getRoomInfo(id: id),
      onError: onEmoteError,
    ),
    // Twitch only - FFZ/BTTV badges are global.
    channel.badges.load(
      isOn: showTwitchBadges,
      ask: () => twitchApi.getBadgesChannel(id: id),
      onError: onBadgeError,
    ),
  ]);

  /// Loads the emote sets the user may use. Twitch lists them on every
  /// connection, so what is there now is replaced, except for a set that fails.
  @action
  Future<void> userEmotesFuture({
    required List<String> emoteSets,
    required Map<String, String> headers,
    required Function onError,
  }) async {
    _userEmoteSetIds = emoteSets;
    final known = _knownEmoteSets;
    Future<void> load(List<String> setIds) async {
      final Map<String, List<Emote>> sets;
      try {
        sets = await twitchApi.getEmotesSets(setIds: setIds);
      } catch (error) {
        // One set that Twitch doesn't take must not cost the others.
        if (error is BadRequestException && setIds.length > 1) {
          await Future.wait([
            for (final setId in setIds) load([setId]),
          ]);
        } else {
          onError(error);
        }
        return;
      }
      await _loadOwnerNames([for (final emotes in sets.values) emotes.first]);
      for (final setId in setIds) {
        if (sets[setId] case final emotes?) {
          known[setId] = (title: _sectionOf(emotes.first), emotes: emotes);
        } else {
          known.remove(setId);
        }
      }
    }

    // Someone can have hundreds, and Twitch takes 25 in a request.
    await Future.wait([
      for (final setIds in emoteSets.slices(25)) load(setIds),
    ]);

    if (known != _knownEmoteSets) return;

    _userEmoteSets = {
      for (final setId in _userEmoteSetIds) setId: ?known[setId],
    };
  }

  /// Loads the emotes of [userId] that aren't in an emote set. Only for someone
  /// who allowed `TwitchFeature.everyEmote`. Never fails, and doesn't touch the
  /// emotes that loaded before.
  ///
  /// Those for following [channelId] are asked for each time. The rest is shared
  /// by all chats, see [GlobalAssetsStore.loadUserEmotes].
  @action
  Future<void> loadMoreUserEmotes({
    required String userId,
    required String channelId,
    required bool Function() isStillWanted,
    bool force = false,
  }) async {
    _userId = userId;
    _channelId = channelId;
    await Future.wait([
      _followerEmotes.load(
        isOn: true,
        ask: () =>
            twitchApi.getFollowerEmotes(userId: userId, channelId: channelId),
        onError: (Object error) =>
            debugPrint("Loading the channel's follower emotes failed: $error"),
      ),
      globalAssetsStore.loadUserEmotes(
        userId: userId,
        isStillWanted: isStillWanted,
        force: force,
      ),
    ]);
    await _loadOwnerNames(_moreUserEmotes);
  }

  /// Drops the user's own emotes, for when they sign out.
  @action
  void clearUserEmotes() {
    _userId = null;
    _followerEmotes.clear();
    _knownEmoteSets = {};
    _userEmoteSets = {};
  }

  /// The channel whose section [emote] is in. Null when it is in another one.
  String? _channelBehind(Emote emote) => switch (emote) {
    Emote(type: EmoteType.twitchUnlocked || EmoteType.twitchGlobal) => null,
    // Twitch owns some sets itself (e.g., the monkey set). Some emotes have no
    // owner, which Twitch writes as nothing at all.
    Emote(ownerId: 'twitch' || '') => null,
    // Each subscription tier is a set, so one channel can own several.
    Emote(:final ownerId) => ownerId,
  };

  /// The menu section for the Twitch emote set that [emote] is in.
  String _sectionOf(Emote emote) {
    if (emote.type == EmoteType.twitchUnlocked) return 'Unlocked Emotes';
    if (emote.type == EmoteType.twitchGlobal || emote.ownerId == 'twitch') {
      return 'Global Emotes';
    }
    return globalAssetsStore.emoteOwnerNames[_channelBehind(emote)] ??
        'Other Emotes';
  }

  /// Looks up the names of the channels behind [emotes] that aren't known yet.
  /// One that fails is left out, so the next connection asks again.
  Future<void> _loadOwnerNames(List<Emote> emotes) async {
    final ids = {
      for (final emote in emotes) ?_channelBehind(emote),
    }.difference({...globalAssetsStore.emoteOwnerNames.keys});
    if (ids.isEmpty) return;
    try {
      // Twitch takes 100 in a request.
      for (final some in ids.slices(100)) {
        final owners = await twitchApi.getUsers(ids: some);
        runInAction(() {
          for (final owner in owners) {
            globalAssetsStore.emoteOwnerNames[owner.id] = owner.displayName;
          }
        });
      }
    } catch (error) {
      debugPrint('Failed to get the owners of emote sets: $error');
    }
  }

  /// Adds an emote to the channel's 7TV ones (e.g., from a live 7TV event).
  @action
  void addChannelEmote(Emote emote) {
    // The app can't show every kind of picture 7TV has.
    if (emote.url.isEmpty) return;
    _changeSevenTV((emotes) => [..._without(emote.name, emotes), emote]);
  }

  /// Removes one of the channel's 7TV emotes by name (e.g., from a live 7TV
  /// event). Another service's emote of that name stays.
  @action
  void removeChannelEmote(String emoteName) =>
      _changeSevenTV((emotes) => _without(emoteName, emotes));

  void _changeSevenTV(List<Emote> Function(List<Emote> emotes) change) {
    final (setId, emotes) = _own.sevenTV.value;
    _own.sevenTV.value = (setId, change(emotes));
  }

  List<Emote> _without(String name, List<Emote> emotes) => [
    for (final emote in emotes)
      if (emote.name != name) emote,
  ];

  /// A chat that closed holds nothing open. Answers still on their way end up
  /// in lists that nothing shows.
  void dispose() {}
}

/// What each service has for one channel.
class _ChannelAssets {
  /// Null until Twitch answered.
  final twitch = _Asset<List<Emote>?>(null);
  final sevenTV = _Asset<(String?, List<Emote>)>((null, const []));
  final bttv = _Asset<List<Emote>>(const []);
  final ffz = _Asset<(RoomFFZ?, List<Emote>)>((null, const []));

  final badges = _Asset<Map<String, ChatBadge>>(const {});

  /// The emotes by name. When two services have one, the later one wins.
  Map<String, Emote> get emotes => {
    for (final service in [
      twitch.value ?? const <Emote>[],
      sevenTV.value.$2,
      bttv.value,
      ffz.value.$2,
    ])
      for (final emote in service) emote.name: emote,
  };
}

/// One thing a service has for a channel.
class _Asset<T> {
  _Asset(this._nothing);

  final T _nothing;
  late final _value = Observable<T>(_nothing);

  /// How many requests there were, and the latest that settled [value]. An
  /// answer to one before that is too old.
  var _requests = 0;
  var _settled = 0;

  T get value => _value.value;
  set value(T newValue) => runInAction(() => _value.value = newValue);

  /// Drops [value] and every answer still on its way.
  void clear() {
    _settled = ++_requests;
    value = _nothing;
  }

  /// Replaces [value] with what [ask] gives, or with nothing when this is off
  /// or the service doesn't know the channel. When it can't answer, [value]
  /// stays, and an earlier request may still fill it. Never fails.
  Future<void> load({
    required bool isOn,
    required Future<T> Function() ask,
    required Function onError,
  }) async {
    final request = ++_requests;
    void settle(T newValue) {
      if (request < _settled) return;
      _settled = request;
      value = newValue;
    }

    if (!isOn) return settle(_nothing);

    try {
      settle(await ask());
    } catch (error) {
      if (error is NotFoundException) settle(_nothing);
      onError(error);
    }
  }
}

/// The emotes of one Twitch emote set, and the menu section they are in.
typedef _UserEmoteSet = ({String title, List<Emote> emotes});

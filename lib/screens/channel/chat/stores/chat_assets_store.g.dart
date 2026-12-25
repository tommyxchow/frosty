// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'chat_assets_store.dart';

// **************************************************************************
// StoreGenerator
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, unnecessary_brace_in_string_interps, unnecessary_lambdas, prefer_expression_function_bodies, lines_longer_than_80_chars, avoid_as, avoid_annotating_with_dynamic, no_leading_underscores_for_local_identifiers

mixin _$ChatAssetsStore on ChatAssetsStoreBase, Store {
  Computed<List<Emote>>? _$bttvEmotesComputed;

  @override
  List<Emote> get bttvEmotes => (_$bttvEmotesComputed ??= Computed<List<Emote>>(
    () => super.bttvEmotes,
    name: 'ChatAssetsStoreBase.bttvEmotes',
  )).value;
  Computed<List<Emote>>? _$ffzEmotesComputed;

  @override
  List<Emote> get ffzEmotes => (_$ffzEmotesComputed ??= Computed<List<Emote>>(
    () => super.ffzEmotes,
    name: 'ChatAssetsStoreBase.ffzEmotes',
  )).value;
  Computed<List<Emote>>? _$sevenTVEmotesComputed;

  @override
  List<Emote> get sevenTVEmotes =>
      (_$sevenTVEmotesComputed ??= Computed<List<Emote>>(
        () => super.sevenTVEmotes,
        name: 'ChatAssetsStoreBase.sevenTVEmotes',
      )).value;
  Computed<Map<String, Emote>>? _$emoteToObjectComputed;

  @override
  Map<String, Emote> get emoteToObject =>
      (_$emoteToObjectComputed ??= Computed<Map<String, Emote>>(
        () => super.emoteToObject,
        name: 'ChatAssetsStoreBase.emoteToObject',
      )).value;
  Computed<Map<String, ChatBadge>>? _$twitchBadgesToObjectComputed;

  @override
  Map<String, ChatBadge> get twitchBadgesToObject =>
      (_$twitchBadgesToObjectComputed ??= Computed<Map<String, ChatBadge>>(
        () => super.twitchBadgesToObject,
        name: 'ChatAssetsStoreBase.twitchBadgesToObject',
      )).value;
  Computed<Map<String, Emote>>? _$userEmoteToObjectComputed;

  @override
  Map<String, Emote> get userEmoteToObject =>
      (_$userEmoteToObjectComputed ??= Computed<Map<String, Emote>>(
        () => super.userEmoteToObject,
        name: 'ChatAssetsStoreBase.userEmoteToObject',
      )).value;
  Computed<Map<String, List<Emote>>>? _$userEmoteSectionToEmotesComputed;

  @override
  Map<String, List<Emote>> get userEmoteSectionToEmotes =>
      (_$userEmoteSectionToEmotesComputed ??=
              Computed<Map<String, List<Emote>>>(
                () => super.userEmoteSectionToEmotes,
                name: 'ChatAssetsStoreBase.userEmoteSectionToEmotes',
              ))
          .value;

  late final _$_channelEmoteToObjectAtom = Atom(
    name: 'ChatAssetsStoreBase._channelEmoteToObject',
    context: context,
  );

  ObservableMap<String, Emote> get channelEmoteToObject {
    _$_channelEmoteToObjectAtom.reportRead();
    return super._channelEmoteToObject;
  }

  @override
  ObservableMap<String, Emote> get _channelEmoteToObject =>
      channelEmoteToObject;

  @override
  set _channelEmoteToObject(ObservableMap<String, Emote> value) {
    _$_channelEmoteToObjectAtom.reportWrite(
      value,
      super._channelEmoteToObject,
      () {
        super._channelEmoteToObject = value;
      },
    );
  }

  late final _$_channelTwitchBadgesAtom = Atom(
    name: 'ChatAssetsStoreBase._channelTwitchBadges',
    context: context,
  );

  Map<String, ChatBadge> get channelTwitchBadges {
    _$_channelTwitchBadgesAtom.reportRead();
    return super._channelTwitchBadges;
  }

  @override
  Map<String, ChatBadge> get _channelTwitchBadges => channelTwitchBadges;

  @override
  set _channelTwitchBadges(Map<String, ChatBadge> value) {
    _$_channelTwitchBadgesAtom.reportWrite(
      value,
      super._channelTwitchBadges,
      () {
        super._channelTwitchBadges = value;
      },
    );
  }

  late final _$_channelTwitchEmotesAtom = Atom(
    name: 'ChatAssetsStoreBase._channelTwitchEmotes',
    context: context,
  );

  @override
  List<Emote>? get _channelTwitchEmotes {
    _$_channelTwitchEmotesAtom.reportRead();
    return super._channelTwitchEmotes;
  }

  @override
  set _channelTwitchEmotes(List<Emote>? value) {
    _$_channelTwitchEmotesAtom.reportWrite(
      value,
      super._channelTwitchEmotes,
      () {
        super._channelTwitchEmotes = value;
      },
    );
  }

  late final _$_userEmoteSetsAtom = Atom(
    name: 'ChatAssetsStoreBase._userEmoteSets',
    context: context,
  );

  @override
  Map<String, ({List<Emote> emotes, String title})> get _userEmoteSets {
    _$_userEmoteSetsAtom.reportRead();
    return super._userEmoteSets;
  }

  @override
  set _userEmoteSets(Map<String, ({List<Emote> emotes, String title})> value) {
    _$_userEmoteSetsAtom.reportWrite(value, super._userEmoteSets, () {
      super._userEmoteSets = value;
    });
  }

  late final _$_userTo7TVBadgesAtom = Atom(
    name: 'ChatAssetsStoreBase._userTo7TVBadges',
    context: context,
  );

  Map<String, List<ChatBadge>> get userTo7TVBadges {
    _$_userTo7TVBadgesAtom.reportRead();
    return super._userTo7TVBadges;
  }

  @override
  Map<String, List<ChatBadge>> get _userTo7TVBadges => userTo7TVBadges;

  @override
  set _userTo7TVBadges(Map<String, List<ChatBadge>> value) {
    _$_userTo7TVBadgesAtom.reportWrite(value, super._userTo7TVBadges, () {
      super._userTo7TVBadges = value;
    });
  }

  late final _$showEmoteMenuAtom = Atom(
    name: 'ChatAssetsStoreBase.showEmoteMenu',
    context: context,
  );

  @override
  bool get showEmoteMenu {
    _$showEmoteMenuAtom.reportRead();
    return super.showEmoteMenu;
  }

  @override
  set showEmoteMenu(bool value) {
    _$showEmoteMenuAtom.reportWrite(value, super.showEmoteMenu, () {
      super.showEmoteMenu = value;
    });
  }

  late final _$assetsFutureAsyncAction = AsyncAction(
    'ChatAssetsStoreBase.assetsFuture',
    context: context,
  );

  @override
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
  }) {
    return _$assetsFutureAsyncAction.run(
      () => super.assetsFuture(
        channelId: channelId,
        headers: headers,
        onEmoteError: onEmoteError,
        onBadgeError: onBadgeError,
        showTwitchEmotes: showTwitchEmotes,
        showTwitchBadges: showTwitchBadges,
        show7TVEmotes: show7TVEmotes,
        showBTTVEmotes: showBTTVEmotes,
        showBTTVBadges: showBTTVBadges,
        showFFZEmotes: showFFZEmotes,
        showFFZBadges: showFFZBadges,
      ),
    );
  }

  late final _$fetchSharedChatAssetsAsyncAction = AsyncAction(
    'ChatAssetsStoreBase.fetchSharedChatAssets',
    context: context,
  );

  @override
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
  }) {
    return _$fetchSharedChatAssetsAsyncAction.run(
      () => super.fetchSharedChatAssets(
        channelId: channelId,
        headers: headers,
        onEmoteError: onEmoteError,
        onBadgeError: onBadgeError,
        showTwitchEmotes: showTwitchEmotes,
        showTwitchBadges: showTwitchBadges,
        show7TVEmotes: show7TVEmotes,
        showBTTVEmotes: showBTTVEmotes,
        showFFZEmotes: showFFZEmotes,
        showFFZBadges: showFFZBadges,
        force: force,
      ),
    );
  }

  late final _$populateSharedChatParticipantsAsyncAction = AsyncAction(
    'ChatAssetsStoreBase.populateSharedChatParticipants',
    context: context,
  );

  @override
  Future<List<String>> populateSharedChatParticipants({
    required String channelId,
    required Function onBadgeError,
  }) {
    return _$populateSharedChatParticipantsAsyncAction.run(
      () => super.populateSharedChatParticipants(
        channelId: channelId,
        onBadgeError: onBadgeError,
      ),
    );
  }

  late final _$userEmotesFutureAsyncAction = AsyncAction(
    'ChatAssetsStoreBase.userEmotesFuture',
    context: context,
  );

  @override
  Future<void> userEmotesFuture({
    required List<String> emoteSets,
    required Map<String, String> headers,
    required Function onError,
  }) {
    return _$userEmotesFutureAsyncAction.run(
      () => super.userEmotesFuture(
        emoteSets: emoteSets,
        headers: headers,
        onError: onError,
      ),
    );
  }

  late final _$ChatAssetsStoreBaseActionController = ActionController(
    name: 'ChatAssetsStoreBase',
    context: context,
  );

  @override
  void addChannelEmote(Emote emote) {
    final _$actionInfo = _$ChatAssetsStoreBaseActionController.startAction(
      name: 'ChatAssetsStoreBase.addChannelEmote',
    );
    try {
      return super.addChannelEmote(emote);
    } finally {
      _$ChatAssetsStoreBaseActionController.endAction(_$actionInfo);
    }
  }

  @override
  void removeChannelEmote(String emoteName) {
    final _$actionInfo = _$ChatAssetsStoreBaseActionController.startAction(
      name: 'ChatAssetsStoreBase.removeChannelEmote',
    );
    try {
      return super.removeChannelEmote(emoteName);
    } finally {
      _$ChatAssetsStoreBaseActionController.endAction(_$actionInfo);
    }
  }

  @override
  String toString() {
    return '''
showEmoteMenu: ${showEmoteMenu},
bttvEmotes: ${bttvEmotes},
ffzEmotes: ${ffzEmotes},
sevenTVEmotes: ${sevenTVEmotes},
emoteToObject: ${emoteToObject},
twitchBadgesToObject: ${twitchBadgesToObject},
userEmoteToObject: ${userEmoteToObject},
userEmoteSectionToEmotes: ${userEmoteSectionToEmotes}
    ''';
  }
}

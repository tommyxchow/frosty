// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'chat_tabs_store.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PersistedChatTab _$PersistedChatTabFromJson(Map<String, dynamic> json) =>
    PersistedChatTab(
      channelId: json['channelId'] as String,
      channelLogin: json['channelLogin'] as String,
      displayName: json['displayName'] as String,
    );

Map<String, dynamic> _$PersistedChatTabToJson(PersistedChatTab instance) =>
    <String, dynamic>{
      'channelId': instance.channelId,
      'channelLogin': instance.channelLogin,
      'displayName': instance.displayName,
    };

// **************************************************************************
// StoreGenerator
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, unnecessary_brace_in_string_interps, unnecessary_lambdas, prefer_expression_function_bodies, lines_longer_than_80_chars, avoid_as, avoid_annotating_with_dynamic, no_leading_underscores_for_local_identifiers

mixin _$ChatTabsStore on ChatTabsStoreBase, Store {
  Computed<ChatTabInfo>? _$activeTabComputed;

  @override
  ChatTabInfo get activeTab => (_$activeTabComputed ??= Computed<ChatTabInfo>(
    () => super.activeTab,
    name: 'ChatTabsStoreBase.activeTab',
  )).value;
  Computed<ChatStore>? _$activeChatStoreComputed;

  @override
  ChatStore get activeChatStore =>
      (_$activeChatStoreComputed ??= Computed<ChatStore>(
        () => super.activeChatStore,
        name: 'ChatTabsStoreBase.activeChatStore',
      )).value;
  Computed<bool>? _$canAddTabComputed;

  @override
  bool get canAddTab => (_$canAddTabComputed ??= Computed<bool>(
    () => super.canAddTab,
    name: 'ChatTabsStoreBase.canAddTab',
  )).value;
  Computed<bool>? _$showTabBarComputed;

  @override
  bool get showTabBar => (_$showTabBarComputed ??= Computed<bool>(
    () => super.showTabBar,
    name: 'ChatTabsStoreBase.showTabBar',
  )).value;
  Computed<Map<String, UserTwitch>>? _$mergedChannelIdToUserTwitchComputed;

  @override
  Map<String, UserTwitch> get mergedChannelIdToUserTwitch =>
      (_$mergedChannelIdToUserTwitchComputed ??=
              Computed<Map<String, UserTwitch>>(
                () => super.mergedChannelIdToUserTwitch,
                name: 'ChatTabsStoreBase.mergedChannelIdToUserTwitch',
              ))
          .value;
  Computed<List<MergedMessage>>? _$mergedMessagesComputed;

  @override
  List<MergedMessage> get mergedMessages =>
      (_$mergedMessagesComputed ??= Computed<List<MergedMessage>>(
        () => super.mergedMessages,
        name: 'ChatTabsStoreBase.mergedMessages',
      )).value;
  Computed<int>? _$mergedBufferCountComputed;

  @override
  int get mergedBufferCount => (_$mergedBufferCountComputed ??= Computed<int>(
    () => super.mergedBufferCount,
    name: 'ChatTabsStoreBase.mergedBufferCount',
  )).value;

  late final _$_tabsAtom = Atom(
    name: 'ChatTabsStoreBase._tabs',
    context: context,
  );

  ObservableList<ChatTabInfo> get tabs {
    _$_tabsAtom.reportRead();
    return super._tabs;
  }

  @override
  ObservableList<ChatTabInfo> get _tabs => tabs;

  @override
  set _tabs(ObservableList<ChatTabInfo> value) {
    _$_tabsAtom.reportWrite(value, super._tabs, () {
      super._tabs = value;
    });
  }

  late final _$activeTabIndexAtom = Atom(
    name: 'ChatTabsStoreBase.activeTabIndex',
    context: context,
  );

  @override
  int get activeTabIndex {
    _$activeTabIndexAtom.reportRead();
    return super.activeTabIndex;
  }

  @override
  set activeTabIndex(int value) {
    _$activeTabIndexAtom.reportWrite(value, super.activeTabIndex, () {
      super.activeTabIndex = value;
    });
  }

  late final _$mergedModeAtom = Atom(
    name: 'ChatTabsStoreBase.mergedMode',
    context: context,
  );

  @override
  bool get mergedMode {
    _$mergedModeAtom.reportRead();
    return super.mergedMode;
  }

  @override
  set mergedMode(bool value) {
    _$mergedModeAtom.reportWrite(value, super.mergedMode, () {
      super.mergedMode = value;
    });
  }

  late final _$_mergedAutoScrollAtom = Atom(
    name: 'ChatTabsStoreBase._mergedAutoScroll',
    context: context,
  );

  bool get mergedAutoScroll {
    _$_mergedAutoScrollAtom.reportRead();
    return super._mergedAutoScroll;
  }

  @override
  bool get _mergedAutoScroll => mergedAutoScroll;

  @override
  set _mergedAutoScroll(bool value) {
    _$_mergedAutoScrollAtom.reportWrite(value, super._mergedAutoScroll, () {
      super._mergedAutoScroll = value;
    });
  }

  late final _$_mergedRenderedMessagesAtom = Atom(
    name: 'ChatTabsStoreBase._mergedRenderedMessages',
    context: context,
  );

  List<MergedMessage> get mergedRenderedMessages {
    _$_mergedRenderedMessagesAtom.reportRead();
    return super._mergedRenderedMessages;
  }

  @override
  List<MergedMessage> get _mergedRenderedMessages => mergedRenderedMessages;

  @override
  set _mergedRenderedMessages(List<MergedMessage> value) {
    _$_mergedRenderedMessagesAtom.reportWrite(
      value,
      super._mergedRenderedMessages,
      () {
        super._mergedRenderedMessages = value;
      },
    );
  }

  late final _$_mergedSnapshotAtom = Atom(
    name: 'ChatTabsStoreBase._mergedSnapshot',
    context: context,
  );

  @override
  _MergedSnapshot? get _mergedSnapshot {
    _$_mergedSnapshotAtom.reportRead();
    return super._mergedSnapshot;
  }

  @override
  set _mergedSnapshot(_MergedSnapshot? value) {
    _$_mergedSnapshotAtom.reportWrite(value, super._mergedSnapshot, () {
      super._mergedSnapshot = value;
    });
  }

  late final _$ChatTabsStoreBaseActionController = ActionController(
    name: 'ChatTabsStoreBase',
    context: context,
  );

  @override
  void _refreshMergedMessages() {
    final _$actionInfo = _$ChatTabsStoreBaseActionController.startAction(
      name: 'ChatTabsStoreBase._refreshMergedMessages',
    );
    try {
      return super._refreshMergedMessages();
    } finally {
      _$ChatTabsStoreBaseActionController.endAction(_$actionInfo);
    }
  }

  @override
  void toggleMergedMode() {
    final _$actionInfo = _$ChatTabsStoreBaseActionController.startAction(
      name: 'ChatTabsStoreBase.toggleMergedMode',
    );
    try {
      return super.toggleMergedMode();
    } finally {
      _$ChatTabsStoreBaseActionController.endAction(_$actionInfo);
    }
  }

  @override
  void resumeMergedScroll() {
    final _$actionInfo = _$ChatTabsStoreBaseActionController.startAction(
      name: 'ChatTabsStoreBase.resumeMergedScroll',
    );
    try {
      return super.resumeMergedScroll();
    } finally {
      _$ChatTabsStoreBaseActionController.endAction(_$actionInfo);
    }
  }

  @override
  void activateTab(int index) {
    final _$actionInfo = _$ChatTabsStoreBaseActionController.startAction(
      name: 'ChatTabsStoreBase.activateTab',
    );
    try {
      return super.activateTab(index);
    } finally {
      _$ChatTabsStoreBaseActionController.endAction(_$actionInfo);
    }
  }

  @override
  bool addTab({
    required String channelId,
    required String channelLogin,
    required String displayName,
  }) {
    final _$actionInfo = _$ChatTabsStoreBaseActionController.startAction(
      name: 'ChatTabsStoreBase.addTab',
    );
    try {
      return super.addTab(
        channelId: channelId,
        channelLogin: channelLogin,
        displayName: displayName,
      );
    } finally {
      _$ChatTabsStoreBaseActionController.endAction(_$actionInfo);
    }
  }

  @override
  void deactivateTab(int index) {
    final _$actionInfo = _$ChatTabsStoreBaseActionController.startAction(
      name: 'ChatTabsStoreBase.deactivateTab',
    );
    try {
      return super.deactivateTab(index);
    } finally {
      _$ChatTabsStoreBaseActionController.endAction(_$actionInfo);
    }
  }

  @override
  bool removeTab(int index) {
    final _$actionInfo = _$ChatTabsStoreBaseActionController.startAction(
      name: 'ChatTabsStoreBase.removeTab',
    );
    try {
      return super.removeTab(index);
    } finally {
      _$ChatTabsStoreBaseActionController.endAction(_$actionInfo);
    }
  }

  @override
  void reorderTab(int oldIndex, int newIndex) {
    final _$actionInfo = _$ChatTabsStoreBaseActionController.startAction(
      name: 'ChatTabsStoreBase.reorderTab',
    );
    try {
      return super.reorderTab(oldIndex, newIndex);
    } finally {
      _$ChatTabsStoreBaseActionController.endAction(_$actionInfo);
    }
  }

  @override
  void setActiveTab(int index, {bool silent = false}) {
    final _$actionInfo = _$ChatTabsStoreBaseActionController.startAction(
      name: 'ChatTabsStoreBase.setActiveTab',
    );
    try {
      return super.setActiveTab(index, silent: silent);
    } finally {
      _$ChatTabsStoreBaseActionController.endAction(_$actionInfo);
    }
  }

  @override
  String toString() {
    return '''
activeTabIndex: ${activeTabIndex},
mergedMode: ${mergedMode},
activeTab: ${activeTab},
activeChatStore: ${activeChatStore},
canAddTab: ${canAddTab},
showTabBar: ${showTabBar},
mergedChannelIdToUserTwitch: ${mergedChannelIdToUserTwitch},
mergedMessages: ${mergedMessages},
mergedBufferCount: ${mergedBufferCount}
    ''';
  }
}

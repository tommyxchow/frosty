import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:frosty/apis/bttv_api.dart';
import 'package:frosty/apis/ffz_api.dart';
import 'package:frosty/apis/seventv_api.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/models/irc.dart';
import 'package:frosty/models/user.dart';
import 'package:frosty/screens/channel/chat/details/chat_details_store.dart';
import 'package:frosty/screens/channel/chat/stores/chat_assets_store.dart';
import 'package:frosty/screens/channel/chat/stores/chat_interaction_pause.dart';
import 'package:frosty/screens/channel/chat/stores/chat_store.dart';
import 'package:frosty/screens/channel/chat/stores/following_scroll_controller.dart';
import 'package:frosty/screens/channel/chat/stores/sleep_timer.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:frosty/stores/global_assets_store.dart';
import 'package:frosty/utils.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobx/mobx.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

part 'chat_tabs_store.g.dart';

/// Lightweight data class for persisting chat tab info to settings.
/// Does NOT include ChatStore since WebSocket connections cannot be persisted.
@JsonSerializable()
class PersistedChatTab {
  final String channelId;
  final String channelLogin;
  final String displayName;

  const PersistedChatTab({
    required this.channelId,
    required this.channelLogin,
    required this.displayName,
  });

  factory PersistedChatTab.fromJson(Map<String, dynamic> json) =>
      _$PersistedChatTabFromJson(json);
  Map<String, dynamic> toJson() => _$PersistedChatTabToJson(this);

  /// Create from a ChatTabInfo (for syncing current tabs to settings).
  factory PersistedChatTab.fromChatTabInfo(ChatTabInfo info) =>
      PersistedChatTab(
        channelId: info.channelId,
        channelLogin: info.channelLogin,
        displayName: info.displayName,
      );
}

/// Data class holding information about a chat tab.
class ChatTabInfo {
  final String channelId;
  final String channelLogin;
  final String displayName;

  final Observable<ChatStore?> _chatStore;

  /// The ChatStore for this tab. Null until the tab is activated (lazy loading).
  ChatStore? get chatStore => _chatStore.value;
  set chatStore(ChatStore? store) => _chatStore.value = store;

  final _lastSeenMessageId = Observable<String?>(null);

  /// The id of the most recent message visible the last time the user viewed
  /// this tab. Used to compute unread state — null means "no baseline yet".
  String? get lastSeenMessageId => _lastSeenMessageId.value;
  set lastSeenMessageId(String? id) => _lastSeenMessageId.value = id;

  /// Whether there are messages the user hasn't seen. Computed, so the tab bar
  /// rebuilds when this changes and not on every message.
  late final hasUnseenMessages = Computed(() {
    final store = chatStore;
    if (store == null) return false;
    final latest = latestMessageId(store);
    return latest != null && latest != lastSeenMessageId;
  });

  /// Whether this is the primary tab (first tab, cannot be removed).
  final bool isPrimary;

  /// Whether this tab has been activated (chatStore created).
  bool get isActivated => chatStore != null;

  ChatTabInfo({
    required this.channelId,
    required this.channelLogin,
    required this.displayName,
    ChatStore? chatStore,
    required this.isPrimary,
  }) : _chatStore = Observable(chatStore);
}

/// The id of the last message in [store], or null if there is none. Skips
/// system messages, which have no id.
///
/// While a chat is scrolled up, new messages wait in its buffer. They count
/// unless [shownOnly] is set, or you wrote them all yourself.
String? latestMessageId(ChatStore store, {bool shownOnly = false}) {
  String? latestIn(List<IRCMessage> messages) {
    for (var i = messages.length - 1; i >= 0; i--) {
      final id = messages[i].tags['id'];
      if (id != null) return id;
    }
    return null;
  }

  final waiting = !shownOnly && store.hasMissedMessages
      ? latestIn(store.messageBuffer)
      : null;
  return waiting ?? latestIn(store.messages);
}

/// A message paired with its source ChatStore for merged view rendering.
class MergedMessage {
  final IRCMessage ircMessage;
  final ChatStore chatStore;

  const MergedMessage({required this.ircMessage, required this.chatStore});
}

/// The merged list as it was when the user scrolled up.
class _MergedSnapshot {
  final List<MergedMessage> messages;

  /// How many messages each chat had, to tell how many are new since.
  final Map<ChatStore, int> counts;

  /// The latest message of each chat, which has been read.
  final Map<ChatStore, String?> latestIds;

  const _MergedSnapshot({
    required this.messages,
    required this.counts,
    required this.latestIds,
  });
}

/// Store that manages multiple chat tabs.
class ChatTabsStore = ChatTabsStoreBase with _$ChatTabsStore;

abstract class ChatTabsStoreBase with Store {
  /// Maximum number of tabs allowed.
  static const maxTabs = 10;

  /// Max messages to render in merged view when autoscrolling.
  static const _mergedRenderLimit = 100;

  /// API services needed for creating ChatStore instances.
  final TwitchApi twitchApi;
  final BTTVApi bttvApi;
  final FFZApi ffzApi;
  final SevenTVApi sevenTVApi;

  /// Global stores passed to each ChatStore.
  final AuthStore authStore;
  final SettingsStore settingsStore;
  final GlobalAssetsStore globalAssetsStore;

  /// The list of open chat tabs.
  @readonly
  var _tabs = ObservableList<ChatTabInfo>();

  /// The index of the currently active tab.
  @observable
  var activeTabIndex = 0;

  /// Returns the currently active tab info.
  @computed
  ChatTabInfo get activeTab => _tabs[activeTabIndex];

  /// Returns the ChatStore of the currently active tab.
  /// The active tab is always activated, so this should never be null.
  @computed
  ChatStore get activeChatStore => _tabs[activeTabIndex].chatStore!;

  /// Whether we can add more tabs (under the limit).
  @computed
  bool get canAddTab => _tabs.length < maxTabs;

  /// Whether the tab bar should be visible (more than 1 tab).
  @computed
  bool get showTabBar => _tabs.length > 1;

  /// Whether merged chat mode is active (session-only, not persisted).
  @observable
  var mergedMode = false;

  /// The chats here that were saved. One that is no longer in the saved list was
  /// closed in another open channel, so it isn't saved again.
  final _saved = <String>{};

  /// Channel profiles for badge rendering in merged view.
  final _tabChannelProfiles = ObservableMap<String, UserTwitch>();

  final SleepTimer _sleepTimer;

  /// How many open channels keep the screen on. One that was opened from a link
  /// is on top of the one before it, which goes on when it closes.
  static var _keepingAwake = 0;
  late final bool _keepsAwake;

  /// The channels whose profile is on its way.
  final _profilesAskedFor = <String>{};

  /// Scroll controller for the merged chat view.
  late final mergedScrollController = FollowingScrollController(
    isFollowing: () => _mergedAutoScroll,
    follow: _followMerged,
  );

  /// Whether the merged view should auto-scroll.
  @readonly
  var _mergedAutoScroll = true;

  /// Timer-driven rendered messages for merged view.
  /// Updated every 200ms to match normal chat's batched flush cadence,
  /// instead of reacting to each per-tab ObservableList mutation.
  @readonly
  var _mergedRenderedMessages = <MergedMessage>[];

  /// Timer that drives merged message rendering at a fixed cadence.
  Timer? _mergedRenderTimer;

  /// Freezes the rendered merged list while the user is touching it, so a
  /// long-press target can't scroll out from under the finger. Gates the
  /// periodic [_refreshMergedMessages]; see [ChatInteractionPause].
  final _interactionPause = ChatInteractionPause();

  /// Hooks for the merged message list to report touch start/move/end (see [Chat]).
  void onMessageListPointerDown(int pointer, Offset position) =>
      _interactionPause.pointerDown(pointer, position);
  void onMessageListPointerMove(int pointer, Offset position) =>
      _interactionPause.pointerMove(pointer, position);
  void onMessageListPointerUp(int pointer) =>
      _interactionPause.pointerUp(pointer);

  /// Frozen snapshot of merged messages when user scrolls up.
  /// Prevents new messages from causing scroll jumps while reading.
  @observable
  _MergedSnapshot? _mergedSnapshot;

  /// Where a line without a time goes in the merged list, once that is settled.
  final _placedAt = Expando<int>();

  /// Combined channel-to-user map for merged view badge rendering.
  @computed
  Map<String, UserTwitch> get mergedChannelIdToUserTwitch {
    final merged = <String, UserTwitch>{};
    for (final tab in _tabs) {
      if (tab.chatStore != null) {
        merged.addAll(tab.chatStore!.assetsStore.channelIdToUserTwitch);
      }
    }
    merged.addAll(_tabChannelProfiles);
    return merged;
  }

  /// Collects the messages of all tabs in the order they were sent, without the
  /// copies of a shared one. [tailCount] limits how many each tab adds, so
  /// autoscroll sorts at most k*100 messages instead of all 50k.
  List<MergedMessage> _collectMergedMessages({int? tailCount}) {
    final collected = <({MergedMessage message, int? sentAt})>[];
    final seenIds = <String>{};
    for (final tab in _tabs) {
      final store = tab.chatStore;
      if (store == null) continue;

      final messages = store.messages;
      final lines = [
        ...messages.skip(
          tailCount == null ? 0 : max(0, messages.length - tailCount),
        ),
        // Only read messageBuffer for paused tabs — their timer won't flush
        // so these messages would otherwise be invisible in merged view.
        if (!store.autoScroll) ...store.messageBuffer,
      ];

      // Twitch sends no time with a line about the room, so it takes the time
      // of the line after it.
      final times = List<int?>.filled(lines.length, null);
      int? next;
      for (var i = lines.length - 1; i >= 0; i--) {
        next = times[i] =
            int.tryParse(lines[i].tags['tmi-sent-ts'] ?? '') ??
            _placedAt[lines[i]] ??
            next;
      }

      for (final (index, line) in lines.indexed) {
        // In a shared chat every channel gets its own copy, with its own id.
        final id = line.tags['source-id'] ?? line.tags['id'];
        if (id != null && !seenIds.add(id)) continue;
        collected.add((
          message: MergedMessage(ircMessage: line, chatStore: store),
          sentAt: times[index],
        ));
      }
    }

    // One with nothing after it is the latest. It keeps that place, so it
    // doesn't slide along with the messages that follow in other chats.
    final latest = collected.fold(
      0,
      (time, line) => max(time, line.sentAt ?? 0),
    );
    int timeOf(({MergedMessage message, int? sentAt}) line) =>
        line.sentAt ?? (_placedAt[line.message.ircMessage] ??= latest + 1);

    // Unlike sort, this keeps lines with the same time in the order they came.
    mergeSort(collected, compare: (a, b) => timeOf(a).compareTo(timeOf(b)));
    return [for (final line in collected) line.message];
  }

  /// The latest messages of all tabs together, for when the list follows chat.
  List<MergedMessage> _collectLatestMergedMessages() {
    final messages = _collectMergedMessages(tailCount: _mergedRenderLimit);
    return messages.sublist(max(0, messages.length - _mergedRenderLimit));
  }

  /// Interleaved messages from all activated tabs, sorted by timestamp.
  /// During autoscroll, returns timer-driven [_mergedRenderedMessages] which
  /// updates every 200ms — matching normal chat's batched flush cadence.
  /// When scrolled up, returns a frozen snapshot.
  @computed
  List<MergedMessage> get mergedMessages {
    final snapshot = _mergedSnapshot;
    if (!_mergedAutoScroll && snapshot != null) {
      // A chat gets a new list when a moderator removes something. A new view
      // of the same messages shows that, and costs nothing.
      for (final store in snapshot.counts.keys) {
        store.messages;
      }
      return UnmodifiableListView(snapshot.messages);
    }
    return _mergedRenderedMessages;
  }

  /// Refreshes the rendered merged messages. Called by the render timer.
  void _refreshMergedMessages() {
    // Hold the rendered list still while the user is touching it so a
    // long-press target stays put for the duration of the press.
    if (!_mergedAutoScroll || _interactionPause.isPaused) return;
    // While nobody talks, there is nothing to refresh.
    if (_stopWatchingMerged != null) return;

    var isCollected = false;
    _stopWatchingMerged = autorun((_) {
      // The second run is a change in one of the chats.
      if (isCollected) return _forgetMerged();
      isCollected = true;
      final latest = _collectLatestMergedMessages();
      runInAction(() => _mergedRenderedMessages = latest);
    });
  }

  /// Set while the rendered merged messages are what the chats have.
  ReactionDisposer? _stopWatchingMerged;

  /// Has the next refresh put the merged messages together again.
  void _forgetMerged() {
    _stopWatchingMerged?.call();
    _stopWatchingMerged = null;
  }

  /// Every message in [store], shown or waiting.
  static int _messageCount(ChatStore store) =>
      store.messages.length + store.messageBuffer.length;

  /// Count of new messages since the user scrolled up (for "N new messages").
  @computed
  int get mergedBufferCount {
    final snapshot = _mergedSnapshot;
    if (_mergedAutoScroll || snapshot == null) return 0;

    var count = 0;
    for (final tab in _tabs) {
      final store = tab.chatStore;
      if (store == null) continue;
      count += max(0, _messageCount(store) - (snapshot.counts[store] ?? 0));
    }
    return count;
  }

  /// Keeps the merged list still while the user reads back.
  _MergedSnapshot _takeMergedSnapshot() {
    final stores = [for (final tab in _tabs) ?tab.chatStore];
    return _MergedSnapshot(
      messages: _collectMergedMessages(),
      counts: {for (final store in stores) store: _messageCount(store)},
      latestIds: {for (final store in stores) store: latestMessageId(store)},
    );
  }

  /// Takes the messages of a chat that is about to close out of the merged list.
  /// A shared one stays if another chat has a copy.
  void _removeFromMerged(ChatStore? store) {
    if (store == null) return;
    final copies = <String, MergedMessage>{
      for (final tab in _tabs)
        if (tab.chatStore case final other? when other != store)
          for (final line in [...other.messages, ...other.messageBuffer])
            ?line.tags['source-id']: MergedMessage(
              ircMessage: line,
              chatStore: other,
            ),
    };
    List<MergedMessage> without(List<MergedMessage> messages) => [
      for (final message in messages)
        if (message.chatStore != store)
          message
        else
          ?copies[message.ircMessage.tags['source-id']],
    ];

    _mergedRenderedMessages = without(_mergedRenderedMessages);
    final snapshot = _mergedSnapshot;
    if (snapshot != null) {
      _mergedSnapshot = _MergedSnapshot(
        messages: without(snapshot.messages),
        counts: snapshot.counts,
        latestIds: snapshot.latestIds,
      );
    }
  }

  /// Turns merging off once there is nothing left to merge. The menu that does
  /// it needs two connected chats too.
  void _endMergedModeIfAlone() {
    if (mergedMode && _tabs.where((tab) => tab.isActivated).length < 2) {
      _endMergedMode();
    }
  }

  void _endMergedMode() {
    // What was on screen in the merged list has been read.
    for (final tab in _tabs) {
      final store = tab.chatStore;
      if (store == null) continue;
      tab.lastSeenMessageId = _mergedAutoScroll
          ? latestMessageId(store)
          : _mergedSnapshot?.latestIds[store] ?? tab.lastSeenMessageId;
    }

    mergedMode = false;
    _mergedRenderTimer?.cancel();
    _mergedRenderTimer = null;
    _mergedRenderedMessages = [];
    _mergedSnapshot = null;
    _forgetMerged();
  }

  /// Drops the user's emotes from every open chat when they sign out, since a
  /// guest can't send any of them.
  late final ReactionDisposer _disposeSignOut;
  late final ReactionDisposer _disposeRemembering;

  /// Public getter for the tabs list.
  List<ChatTabInfo> get tabs => _tabs;

  ChatTabsStoreBase({
    required this.twitchApi,
    required this.bttvApi,
    required this.ffzApi,
    required this.sevenTVApi,
    required this.authStore,
    required this.settingsStore,
    required this.globalAssetsStore,
    required String primaryChannelId,
    required String primaryChannelLogin,
    required String primaryDisplayName,
    void Function()? stopVideo,
  }) : _sleepTimer = SleepTimer(stopVideo: stopVideo) {
    _keepsAwake = settingsStore.keepScreenAwake;
    if (_keepsAwake && _keepingAwake++ == 0) WakelockPlus.enable();

    // Initialize with the primary channel tab
    _addPrimaryTab(
      channelId: primaryChannelId,
      channelLogin: primaryChannelLogin,
      displayName: primaryDisplayName,
    );

    // Restore persisted secondary tabs if feature is enabled
    if (settingsStore.persistChatTabs) {
      _restoreSecondaryTabs(primaryChannelId: primaryChannelId);
    }

    // Turning it off empties the saved list, which closes nothing.
    _disposeRemembering = reaction(
      (_) => settingsStore.persistChatTabs,
      (_) => _saved.clear(),
    );

    // Signing out, or in as someone else.
    _disposeSignOut = reaction((_) => authStore.user.details?.id, (_) {
      for (final tab in _tabs) {
        tab.chatStore?.assetsStore.clearUserEmotes();
      }
    });

    // Set up merged scroll listener once (reused across toggle cycles)
    mergedScrollController.addListener(() {
      if (!mergedScrollController.hasClients) return;
      runInAction(() {
        if (mergedScrollController.position.pixels <= 0) {
          if (!_mergedAutoScroll) _followMerged();
        } else if (mergedScrollController.position.pixels > 0) {
          if (_mergedAutoScroll) {
            // Capture snapshot so the list stays frozen while scrolling
            _mergedSnapshot = _takeMergedSnapshot();
            _mergedAutoScroll = false;
          }
        }
      });
    });
  }

  /// Creates a ChatStore for a given channel.
  ChatStore _createChatStore({
    required String channelId,
    required String channelLogin,
    required String displayName,
  }) {
    late final ChatStore chatStore;
    return chatStore = ChatStore(
      twitchApi: twitchApi,
      channelName: channelLogin,
      channelId: channelId,
      displayName: displayName,
      auth: authStore,
      settings: settingsStore,
      sleepTimer: _sleepTimer,
      onSendFailed: (reason) => _showSendFailure(chatStore, reason),
      chatDetailsStore: ChatDetailsStore(
        twitchApi: twitchApi,
        channelName: channelLogin,
      ),
      assetsStore: ChatAssetsStore(
        twitchApi: twitchApi,
        ffzApi: ffzApi,
        bttvApi: bttvApi,
        sevenTVApi: sevenTVApi,
        globalAssetsStore: globalAssetsStore,
      ),
    );
  }

  /// Says why a message to [chat] wasn't sent, in the chat that is shown.
  void _showSendFailure(ChatStore chat, String reason) {
    final shown = activeChatStore;
    if (shown == chat) return chat.updateNotification(reason);
    final name = getReadableName(chat.displayName, chat.channelName);
    shown.updateNotification('$name: $reason');
  }

  /// Toggles merged chat mode. Only already-activated tabs are included;
  /// tapping a lazy tab in merged mode activates it and adds it to the merge.
  @action
  void toggleMergedMode() {
    if (mergedMode) {
      _endMergedMode();
    } else {
      mergedMode = true;
      // Reset scroll state
      _mergedAutoScroll = true;
      _mergedSnapshot = null;
      // Fetch channel profiles for activated tabs only
      for (final tab in _tabs) {
        if (tab.chatStore != null) {
          _fetchTabChannelProfile(tab);
        }
      }
      // Start render timer — compute immediately then every 200ms
      _refreshMergedMessages();
      _mergedRenderTimer?.cancel();
      _mergedRenderTimer = Timer.periodic(
        const Duration(milliseconds: 200),
        (_) => _refreshMergedMessages(),
      );
    }
  }

  @action
  void _followMerged() {
    _mergedSnapshot = null;
    _mergedAutoScroll = true;
  }

  /// Re-enables auto-scroll and jumps to the latest message in merged view.
  @action
  void resumeMergedScroll() {
    _followMerged();
    // Refresh immediately so the list shows latest messages before the
    // next timer tick.
    _refreshMergedMessages();
    mergedScrollController.jumpTo(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mergedScrollController.hasClients) {
        mergedScrollController.jumpTo(0);
      }
    });
  }

  /// Fetches the channel profile for badge rendering in merged view.
  Future<void> _fetchTabChannelProfile(ChatTabInfo tab) async {
    if (_tabChannelProfiles.containsKey(tab.channelId)) return;
    if (!_profilesAskedFor.add(tab.channelId)) return;
    try {
      final user = await twitchApi.getUser(id: tab.channelId);
      _tabChannelProfiles[tab.channelId] = user;
    } catch (e) {
      debugPrint('Failed to fetch profile for ${tab.channelLogin}: $e');
    } finally {
      _profilesAskedFor.remove(tab.channelId);
    }
  }

  /// Activates a tab by creating its ChatStore if not already activated.
  @action
  void activateTab(int index) {
    if (index < 0 || index >= _tabs.length) return;

    final tab = _tabs[index];
    if (tab.chatStore != null) return; // Already activated

    tab.chatStore = _createChatStore(
      channelId: tab.channelId,
      channelLogin: tab.channelLogin,
      displayName: tab.displayName,
    );
  }

  /// Adds the primary tab (called during initialization).
  void _addPrimaryTab({
    required String channelId,
    required String channelLogin,
    required String displayName,
  }) {
    final chatStore = _createChatStore(
      channelId: channelId,
      channelLogin: channelLogin,
      displayName: displayName,
    );

    _tabs.add(
      ChatTabInfo(
        channelId: channelId,
        channelLogin: channelLogin,
        displayName: displayName,
        chatStore: chatStore,
        isPrimary: true,
      ),
    );
  }

  /// Restores secondary tabs from settings (lazy - no ChatStore created).
  void _restoreSecondaryTabs({required String primaryChannelId}) {
    for (final persisted in settingsStore.secondaryTabs) {
      // Skip if this is the same as the primary tab (already added), or if at
      // max capacity
      if (persisted.channelId == primaryChannelId || _tabs.length >= maxTabs) {
        continue;
      }

      // Add tab without ChatStore (lazy loading)
      _tabs.add(
        ChatTabInfo(
          channelId: persisted.channelId,
          channelLogin: persisted.channelLogin,
          displayName: persisted.displayName,
          isPrimary: false,
        ),
      );
      _saved.add(persisted.channelId);
    }
  }

  /// Syncs current secondary tabs to settings for persistence.
  ///
  /// Saved chats without a tab here stay, unless it is the one just [closed].
  /// They are the channel being watched, had no room, or were added in another
  /// open channel.
  void _syncSecondaryTabsToSettings({String? closed}) {
    if (!settingsStore.persistChatTabs) return;

    final saved = settingsStore.secondaryTabs;
    bool isSaved(String id) => saved.any((tab) => tab.channelId == id);

    _saved.remove(closed);
    final ownIds = {
      for (final tab in _tabs)
        if (!tab.isPrimary) tab.channelId,
    };
    final secondaryTabs = [
      for (final tab in _tabs)
        if (!tab.isPrimary &&
            (isSaved(tab.channelId) || !_saved.contains(tab.channelId)))
          PersistedChatTab.fromChatTabInfo(tab),
    ];
    _saved.addAll(ownIds);

    // Put the others back behind the one they came after.
    String? previousId;
    for (final other in saved) {
      if (other.channelId == closed) continue;
      if (!ownIds.contains(other.channelId)) {
        final previous = secondaryTabs.indexWhere(
          (tab) => tab.channelId == previousId,
        );
        secondaryTabs.insert(previous + 1, other);
      }
      previousId = other.channelId;
    }

    // Update settings (autorun will handle persistence)
    settingsStore.secondaryTabs = secondaryTabs;
  }

  /// Adds a new chat tab for the given channel.
  /// Returns true if the tab was added, false if at limit or duplicate.
  @action
  bool addTab({
    required String channelId,
    required String channelLogin,
    required String displayName,
  }) {
    // Check if at max capacity
    if (_tabs.length >= maxTabs) {
      return false;
    }

    // Check for duplicate channel
    final existingIndex = _tabs.indexWhere((tab) => tab.channelId == channelId);
    if (existingIndex != -1) {
      // Switch to existing tab instead of adding duplicate
      setActiveTab(existingIndex);
      return false;
    }

    // Add the new tab (lazy - no ChatStore yet)
    _tabs.add(
      ChatTabInfo(
        channelId: channelId,
        channelLogin: channelLogin,
        displayName: displayName,
        isPrimary: false,
      ),
    );

    // Switch to the new tab, snapshotting the outgoing tab's lastSeenMessageId.
    setActiveTab(_tabs.length - 1);

    // Sync to settings for persistence
    _syncSecondaryTabsToSettings();

    return true;
  }

  /// Deactivates a tab by disposing its ChatStore without removing the tab.
  /// The tab stays in the tab bar but appears dimmed. Tapping reactivates it.
  @action
  void deactivateTab(int index) {
    if (index < 0 || index >= _tabs.length) return;
    final tab = _tabs[index];
    if (tab.isPrimary) return;
    if (tab.chatStore == null) return;

    // If this is the active tab, switch to primary
    if (index == activeTabIndex) {
      if (mergedMode) _moveInput(from: tab.chatStore, to: _tabs[0].chatStore);
      activeTabIndex = 0;
    }

    // Clean up merged mode state
    if (mergedMode) {
      _tabChannelProfiles.remove(tab.channelId);
      _removeFromMerged(tab.chatStore);
    }

    // Dispose the ChatStore (closes IRC connection)
    tab.chatStore!.dispose();
    tab.chatStore = null;

    _endMergedModeIfAlone();
  }

  /// Removes the tab at the given index.
  /// Returns true if removed, false if primary tab or invalid index.
  @action
  bool removeTab(int index) {
    // Validate index
    if (index < 0 || index >= _tabs.length) {
      return false;
    }

    // Cannot remove primary tab
    if (_tabs[index].isPrimary) {
      return false;
    }

    // Clean up merged mode state
    _tabChannelProfiles.remove(_tabs[index].channelId);
    _removeFromMerged(_tabs[index].chatStore);

    // Remove the tab
    final wasActive = index == activeTabIndex;
    final removed = _tabs.removeAt(index);
    final removedStore = removed.chatStore;

    // Adjust active index if necessary
    if (activeTabIndex >= _tabs.length) {
      activeTabIndex = _tabs.length - 1;
    } else if (activeTabIndex > index) {
      activeTabIndex--;
    }

    // Ensure the new active tab is activated (in case it was lazy)
    activateTab(activeTabIndex);
    if (mergedMode && wasActive) {
      _moveInput(from: removedStore, to: activeChatStore);
    }

    removedStore?.dispose();
    _endMergedModeIfAlone();
    if (mergedMode) _fetchTabChannelProfile(activeTab);

    // Sync to settings for persistence
    _syncSecondaryTabsToSettings(closed: removed.channelId);

    return true;
  }

  /// Reorders a tab from oldIndex to newIndex.
  /// The primary tab (index 0) cannot be moved, and no tab can be placed before it.
  @action
  void reorderTab(int oldIndex, int newIndex) {
    // Primary tab (index 0) cannot be moved, and nothing can move before it
    if (oldIndex == 0 || newIndex == 0) return;

    // onReorderItem already adjusts newIndex for the removed item, so no
    // manual off-by-one correction is needed here.
    if (oldIndex == newIndex) return;

    final tab = _tabs.removeAt(oldIndex);
    _tabs.insert(newIndex, tab);

    // Adjust activeTabIndex to follow the active tab
    if (activeTabIndex == oldIndex) {
      activeTabIndex = newIndex;
    } else if (oldIndex < activeTabIndex && newIndex >= activeTabIndex) {
      activeTabIndex -= 1;
    } else if (oldIndex > activeTabIndex && newIndex <= activeTabIndex) {
      activeTabIndex += 1;
    }

    _syncSecondaryTabsToSettings();
  }

  /// True if [index] has unread messages since the user last viewed it.
  /// Always false for the active tab and in merged mode.
  bool hasUnreadMessages(int index) {
    if (mergedMode) return false;
    if (index == activeTabIndex) return false;
    if (index < 0 || index >= _tabs.length) return false;
    return _tabs[index].hasUnseenMessages.value;
  }

  /// Sets the active tab to the given index.
  ///
  /// When [silent] is true, the current tab's draft text and reply state are
  /// preserved. Used for programmatic switches (e.g., reply/paste routing in
  /// merged mode) where wiping the draft would lose user work.
  @action
  void setActiveTab(int index, {bool silent = false}) {
    if (index >= 0 && index < _tabs.length) {
      // Snapshot the outgoing tab's most recent message id so the unread
      // dot for that tab clears, and only future messages count as unread.
      if (index != activeTabIndex &&
          activeTabIndex >= 0 &&
          activeTabIndex < _tabs.length) {
        final outgoing = _tabs[activeTabIndex];
        final outStore = outgoing.chatStore;
        if (outStore != null) {
          outgoing.lastSeenMessageId = latestMessageId(
            outStore,
            shownOnly: true,
          );
        }
      }

      final outgoingStore = _tabs[activeTabIndex].chatStore;

      // Clear text input and emote menu when switching tabs.
      // Skip in merged mode — tabs act as send-target selectors, not
      // view switches, so draft/reply state should be preserved.
      if (index != activeTabIndex && !silent && !mergedMode) {
        if (outgoingStore != null) {
          // Close emote menu if open
          outgoingStore.assetsStore.showEmoteMenu = false;
          // Unfocus input
          outgoingStore.unfocusInput();
          // A message on its way takes itself out once Twitch has it. If it
          // fails, this is the only copy.
          if (!outgoingStore.isWaitingForAck) {
            // Clear text input
            outgoingStore.textController.clear();
            // Clear reply state
            outgoingStore.replyingToMessage = null;
          }
        }
      }

      // Activate the target tab if not already activated
      activateTab(index);

      if (mergedMode) {
        _fetchTabChannelProfile(_tabs[index]);
        if (!silent) {
          _moveInput(from: outgoingStore, to: _tabs[index].chatStore);
        }
      }

      activeTabIndex = index;
    }
  }

  /// Takes what the user is typing along to another chat, for merged mode, where
  /// all chats look like one but each has its own text box. A reply stays, since
  /// it answers a message in its own chat.
  void _moveInput({required ChatStore? from, required ChatStore? to}) {
    if (from == null || to == null || from == to) return;

    // What is being sent stays in its box until Twitch confirms it.
    if (!from.isWaitingForAck && to.textController.text.isEmpty) {
      to.textController.value = from.textController.value;
      from.textController.clear();
    }
    if (from.textFieldFocusNode.hasFocus) {
      to.canTypeWhileConnecting = true;
      to.safeRequestFocus();
    } else if (from.assetsStore.showEmoteMenu) {
      from.assetsStore.showEmoteMenu = false;
      to.assetsStore.showEmoteMenu = true;
    }
  }

  /// Disposes all ChatStores and cleans up resources.
  void dispose() {
    _mergedRenderTimer?.cancel();
    _mergedRenderTimer = null;
    _interactionPause.reset();
    _disposeSignOut();
    _disposeRemembering();
    _forgetMerged();
    _sleepTimer.dispose();
    for (final tab in _tabs) {
      tab.chatStore?.dispose();
    }
    _tabs.clear();
    mergedScrollController.dispose();

    if (_keepsAwake && --_keepingAwake == 0) WakelockPlus.disable();
  }
}

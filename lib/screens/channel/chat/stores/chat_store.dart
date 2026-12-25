import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io' show HttpClient;
import 'dart:math' show min;

import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/services.dart';
import 'package:frosty/addresses.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/models/badges.dart';
import 'package:frosty/models/emotes.dart';
import 'package:frosty/models/events.dart';
import 'package:frosty/models/irc.dart';
import 'package:frosty/screens/channel/chat/details/chat_details_store.dart';
import 'package:frosty/screens/channel/chat/stores/banned_user_tracker.dart';
import 'package:frosty/screens/channel/chat/stores/chat_assets_store.dart';
import 'package:frosty/screens/channel/chat/stores/chat_interaction_pause.dart';
import 'package:frosty/screens/channel/chat/stores/following_scroll_controller.dart';
import 'package:frosty/screens/channel/chat/stores/shared_chat_bubble_state.dart';
import 'package:frosty/screens/channel/chat/stores/sleep_timer.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:frosty/utils.dart';
import 'package:frosty/utils/twitch_oauth_scopes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobx/mobx.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

part 'chat_store.g.dart';

/// The store and view-model for chat-related activities.
class ChatStore = ChatStoreBase with _$ChatStore;

abstract class ChatStoreBase with Store {
  /// The total maximum amount of messages in chat.
  static const _messageLimit = 5000;

  /// The most characters Twitch takes in one message.
  static const maxMessageLength = 500;

  /// The maximum amount of messages to render when autoscroll is enabled.
  static const _renderMessageLimit = 100;

  /// IRC commands that should bypass chat delay.
  /// These are confirmations/state updates rather than chat messages to sync.
  static const _delayBypassCommands = {
    'USERSTATE',
    'GLOBALUSERSTATE',
    'ROOMSTATE',
    'NOTICE', // Rejection notices need immediate feedback
  };

  /// NOTICE msg-id values indicating message was rejected (from Twitch IRC docs).
  /// https://dev.twitch.tv/docs/irc/msg-id/
  static const _rejectionMsgIds = {
    // Rate limiting
    'msg_slowmode',
    'msg_ratelimit',
    'msg_duplicate',
    // User restrictions
    'msg_banned',
    'msg_timedout',
    'msg_channel_blocked',
    'msg_channel_suspended',
    'msg_suspended',
    // Room mode restrictions
    'msg_emoteonly',
    'msg_subsonly',
    'msg_followersonly',
    'msg_followersonly_followed',
    'msg_followersonly_zero',
    'msg_r9k',
    // Verification requirements
    'msg_verified_email',
    'msg_requires_verified_phone_number',
    // Moderation
    'msg_rejected',
    'msg_rejected_mandatory',
    'msg_bad_characters',
    // Unknown commands, like "/foo"
    'unrecognized_cmd',
  };

  /// How long chat waits for recent messages before it connects without them.
  /// They have to come first, or they would show below live ones.
  static const _historyTimeout = Duration(seconds: 7);

  /// Fallback height used to pad the message list for one frame, until the
  /// real bottom bar reports its measured height via [setBottomBarHeight].
  static const _baseBottomBarHeight = 68.0;

  /// A line break ends an IRC command, so what follows one in a message would
  /// be read as another command.
  static final _lineBreaks = RegExp(r'[\r\n]+');

  /// Server-initiated graceful reconnect notice. Twitch sends this untagged
  /// before maintenance so clients can re-establish ahead of the close.
  static const _serverReconnectNotice = ':tmi.twitch.tv RECONNECT';

  /// What Twitch says before it hangs up on a login it doesn't accept. The same
  /// login would be refused every time.
  /// https://dev.twitch.tv/docs/irc/authenticate-bot/
  static const _loginRefusedNotices = {
    ':tmi.twitch.tv NOTICE * :Login authentication failed',
    ':tmi.twitch.tv NOTICE * :Improperly formatted auth',
  };

  /// Finds any muted word in a lowercased message, or null when nothing is
  /// muted. Built once per settings change by a reaction, not per message.
  RegExp? _mutedWords;

  /// Letters, digits and what joins them. A word ends where these do, so a
  /// comma or an emoji can stand right next to it. An apostrophe between two
  /// letters doesn't end one: muting "can" leaves "can't" alone.
  static const _inWord = r'[\p{L}\p{M}\p{N}_]';

  static RegExp? _buildMutedWords(
    List<String> words, {
    required bool matchWholeWord,
  }) {
    final muted = [
      for (final word in words)
        if (word.trim().toLowerCase() case final word when word.isNotEmpty)
          RegExp.escape(word),
    ].join('|');
    if (muted.isEmpty) return null;
    return RegExp(
      matchWholeWord ? "(?<!$_inWord['’]?)(?:$muted)(?!['’]?$_inWord)" : muted,
      unicode: true,
    );
  }

  bool _isBlocked(String? login) =>
      !_userState.mod &&
      channelName != auth.user.details?.login &&
      auth.user.blockedUsers.any((blocked) => blocked.userLogin == login);

  bool _isMuted(String? text) =>
      text != null && (_mutedWords?.hasMatch(text.toLowerCase()) ?? false);

  /// Whether a single IRC [line] should bypass the chat delay and be handled
  /// immediately. Displayable chat content (PRIVMSG/USERNOTICE and the
  /// moderation CLEARCHAT/CLEARMSG) is delayed, so it stays in sync with the
  /// delayed video. Everything else is handled at once: control/state messages
  /// (USERSTATE/ROOMSTATE/GLOBALUSERSTATE), NOTICE (so a send rejection surfaces
  /// immediately instead of one chat-delay later), the reconnect notice, and
  /// any untagged server line (PING keepalives, CAP, JOIN, the welcome banner)
  /// — delaying those would stall the send-ack, drop the PONG, or never start
  /// the buffer drain.
  bool _lineShouldBypassDelay(String line) {
    if (line.isEmpty || line == _serverReconnectNotice) return true;
    // Displayable chat content is always IRCv3-tagged; an untagged line is
    // never delayed.
    if (!line.startsWith('@')) return true;
    final parts = line.split(' ');
    return parts.length >= 3 && _delayBypassCommands.contains(parts[2]);
  }

  Duration get _chatDelay =>
      Duration(milliseconds: (settings.effectiveChatDelay * 1000).round());

  bool get _hasActiveChatDelay =>
      settings.showVideo && _chatDelay > Duration.zero;

  final TwitchApi twitchApi;

  /// The amount of messages to free (remove) when the [_messageLimit] is reached.
  final _messagesToRemove = (_messageLimit * 0.2).toInt();

  /// The provided auth store to determine login status, get the token, and use the headers for requests.
  final AuthStore auth;

  /// The provided setting store to account for any user-defined behaviors.
  final SettingsStore settings;

  /// The focus node for the textfield to allow for showing and hiding the keyboard/focus.
  final textFieldFocusNode = FocusNode();

  /// The name of the channel to connect to.
  final String channelName;

  /// The channel's ID for API requests.
  final String channelId;

  /// The channel's display name to show on widgets.
  final String displayName;

  /// What time it is. Only a test passes its own.
  final DateTime Function() now;

  /// Told why a message wasn't sent, for when another chat is shown by then.
  /// Without it this chat says so itself.
  final void Function(String reason)? onSendFailed;

  var _shouldDisconnect = false;

  /// The Twitch IRC WebSocket channel.
  WebSocketChannel? _channel;

  /// The subscription that handles the WebSocket connection.
  StreamSubscription? _channelListener;

  WebSocketChannel? _sevenTVChannel;

  /// The subscription that handles the 7TV WebSocket connection.
  StreamSubscription? _sevenTVChannelListener;

  /// The wait before the 7TV line is opened again, and how many lines in a row
  /// were lost within a minute of their hello, or never got one. Otherwise a
  /// struggling server would be asked every second.
  Timer? _sevenTVRetryTimer;
  var _sevenTVRetries = 0;
  DateTime? _sevenTVGreetedAt;
  var _isSevenTVOutageReported = false;

  static const _maxRetries = 5;

  /// How long to wait between tries once the [_maxRetries] quick ones have
  /// failed. Long enough for the phone's radio to go idle in between, and for
  /// ten tabs to stay well under Twitch's limit of 20 joins in 10 seconds.
  static const _slowRetryInterval = Duration(seconds: 30);

  /// Ping interval for both the IRC and 7TV WebSocket sockets. Catches
  /// zombie connections (silent network changes, OS suspends) without
  /// waking the radio every 15s. Twitch's own recommended keepalive tops
  /// out at 600s; community libs (e.g. dank-twitch-irc) sit around 30s.
  static const _pingInterval = Duration(seconds: 60);

  // The retry counter for exponential backoff.
  var _retries = 0;

  // The current time to wait between retries for exponential backoff.
  var _backoffTime = 0;

  /// How long a try may take to be welcomed, so one that never gets an answer
  /// makes way for the next.
  static const _welcomeTimeout = Duration(seconds: 15);

  /// How long Twitch gets to answer when the app comes back.
  static const _returnPingTimeout = Duration(seconds: 5);
  static const _returnPing = 'back';

  // The countdown to the next try, or the long wait after the quick ones.
  Timer? _retryTimer;

  Timer? _welcomeTimer;

  Timer? _returnPingTimer;

  // Whether Twitch refused the login, so only the user can bring chat back.
  var _isLoginRefused = false;

  // Whether the emotes and badges are due once this connection is welcomed.
  var _shouldRefetchAssets = false;

  /// Brings chat back at once when the app returns from the background.
  late final AppLifecycleListener _lifecycleListener;

  // Reference to the reconnect message for in-place updates.
  IRCMessage? _reconnectMessage;

  // Timestamp when reconnection started, for calculating elapsed time.
  DateTime? _reconnectStartTime;

  /// The scroll controller that controls auto-scroll and resume-scroll behavior.
  late final scrollController = FollowingScrollController(
    isFollowing: () => _autoScroll,
    follow: _follow,
  );

  /// The text controller that handles the TextField inputs and sending of messages.
  final textController = TextEditingController();

  /// The chat details store responsible for the chat modes and users in chat.
  final ChatDetailsStore chatDetailsStore;

  /// The assets store responsible for badges, emotes, and the emote menu.
  final ChatAssetsStore assetsStore;

  /// Requested message to be sent by the user. Will only be sent on receipt of a USERNOTICE command.
  IRCMessage? toSend;

  /// Raw text of the most recent outgoing message, retained until the send is
  /// confirmed. Lets the USERSTATE handler build the local echo even when the
  /// message was sent before this session's first USERSTATE arrived (so
  /// [toSend] couldn't be built up front).
  String? _pendingSentMessageText;

  /// Marks an id made up here for a message Twitch never confirmed.
  static const _localIdPrefix = 'local-';

  /// The message being answered, unless Twitch wouldn't know it by its id. An
  /// answer to that one goes out as a normal message.
  IRCMessage? get _replyParent {
    final id = _sentReply?.tags['id'];
    return id == null || id.startsWith(_localIdPrefix) ? null : _sentReply;
  }

  /// What the text field and the reply held when that message was sent. Only
  /// these are cleared once it is confirmed, not what came after.
  var _sentInput = '';

  /// What picked emotes added behind it since.
  var _addedWhileSending = '';
  IRCMessage? _sentReply;

  /// The answer the server still owes since the last send, or null once it has
  /// answered. Every message is followed by a PING, and lines arrive in order,
  /// so its PONG proves that this connection delivered the message.
  String? _awaitedPong;

  /// Numbers the PINGs, so a late answer can't vouch for a newer message.
  var _pingCount = 0;

  /// Whether this connection's USERSTATE for joining has arrived. It says
  /// nothing about a message.
  var _hasJoinUserState = false;

  /// The list of reaction disposer functions that will be used later when disposing.
  final reactions = <ReactionDisposer>[];

  /// The periodic timer used for batching chat message re-renders.
  Timer? _messageBufferTimer;

  /// The list of chat messages to add once autoscroll is resumed.
  /// This is used as an optimization to prevent the list from being updated/shifted while the user is scrolling.
  final messageBuffer = ObservableList<IRCMessage>();

  /// Pending delayed IRC payloads waiting to be rendered. They outlive the
  /// connection they came from, since the video has yet to catch up with them.
  final _pendingChatCallbacks = Queue<_DelayedCallback>();

  /// Pending delayed 7TV payloads waiting to be rendered.
  final _pendingSevenTVCallbacks = Queue<_DelayedCallback>();

  /// Whether messages from others wait because the person is reading back.
  @computed
  bool get hasMissedMessages =>
      !_autoScroll &&
      messageBuffer.any(
        (message) =>
            message.tags['id'] != null &&
            message.user != auth.user.details?.login,
      );

  /// The set of message IDs that have been revealed by the user (for deleted messages).
  final revealedMessageIds = ObservableSet<String>();

  /// User-driven spotlight/hide selections for shared chat participant
  /// channels. See [SharedChatBubbleState].
  final sharedChatBubbles = SharedChatBubbleState();

  @action
  void revealMessage(String id) {
    revealedMessageIds.add(id);
  }

  /// Whether a message from [sourceChannelId] should render faded.
  ///
  /// [overrideCurrentChannelId] is set only when rendering the manual
  /// "merged mode" view (multiple manually-added tabs interleaved), which
  /// always fades non-active-tab messages, gated by [focusCurrentChannel].
  /// Otherwise this is the normal single-connection view, where native
  /// Twitch shared chat defaults to unfaded and only fades once the user
  /// spotlights a participant channel via a chat bubble — an explicit
  /// action that isn't gated by that setting.
  bool shouldFadeMessage({
    required String? sourceChannelId,
    required String? overrideCurrentChannelId,
  }) {
    if (sourceChannelId == null) return false;

    final currentChannelId = overrideCurrentChannelId ?? channelId;
    if (sourceChannelId == currentChannelId) return false;

    final isMerged = overrideCurrentChannelId != null;
    if (isMerged) return settings.focusCurrentChannel;

    return sharedChatBubbles.focusedChannelIds.isNotEmpty &&
        !sharedChatBubbles.isFocused(sourceChannelId);
  }

  /// Timer used for dismissing the notification.
  Timer? _notificationTimer;

  /// Timer used for resetting the sending state if no acknowledgment is received.
  Timer? _sendingTimeoutTimer;

  /// Timer used for updating the chat delay countdown message.
  Timer? _chatDelayCountdownTimer;

  /// Reference to the current countdown message for direct updates (avoids O(n) search).
  IRCMessage? _countdownMessage;

  /// A countdown that is over, still in the list until taking it out moves
  /// nobody who is reading back.
  IRCMessage? _endedCountdownMessage;

  /// Tracks whether the initial chat delay sync has completed for the current session.
  /// Prevents the countdown from re-appearing when latency updates arrive after initial sync.
  bool _chatDelaySyncCompleted = false;

  /// The timer of the channel this chat is in, which outlives the chat. A chat
  /// on its own has its own.
  final SleepTimer sleepTimer;
  final bool _ownsSleepTimer;

  /// A notification message to display above the chat.
  @readonly
  String? _notification;

  /// The list of chat messages to render and display.
  @readonly
  var _messages = ObservableList<IRCMessage>();

  /// The list of chat messages that should be rendered. Used to prevent jank when resuming scroll.
  @computed
  List<IRCMessage> get renderMessages {
    // Filter out messages from shared chat participant channels the user
    // has hidden. Short-circuit when nothing is hidden (the common case).
    // This comes before the limit, or a busy hidden channel would leave little
    // or nothing to show.
    final hidden = sharedChatBubbles.hiddenChannelIds;
    final base = hidden.isEmpty
        ? _messages
        : _messages
              .where((message) => !hidden.contains(message.sourceChannelId))
              .toList();

    // If autoscroll is disabled, render ALL messages in chat.
    // The second condition is to prevent an out-of-range index error with sublist.
    return (!_autoScroll || base.length < _renderMessageLimit)
        ? base
        : base.sublist(base.length - _renderMessageLimit);
  }

  /// If the chat should automatically scroll/jump to the latest message.
  @readonly
  var _autoScroll = true;

  /// Tracks users banned/timed-out via CLEARCHAT so the moderation menu only
  /// offers an unban action when it applies.
  final _bannedUserTracker = BannedUserTracker();

  /// Whether [userId] is currently banned or within an unexpired timeout
  /// (as observed from CLEARCHAT in this session).
  bool isUserBannedOrTimedOut(String userId) =>
      _bannedUserTracker.isBannedOrTimedOut(userId, now());

  /// Forget a user's ban state after a successful unban so the action hides.
  void clearUserBanState(String userId) => _bannedUserTracker.clear(userId);

  /// Freezes the rendered list while the user is touching it, so a long-press
  /// target can't scroll out from under the finger and get its gesture
  /// recognizer disposed mid-press. Plain field (not observable): it only gates
  /// the periodic [addMessages] flush, which reads it each 200ms tick.
  final _interactionPause = ChatInteractionPause();

  /// Hooks for the message list to report touch start/move/end (see [Chat]).
  void onMessageListPointerDown(int pointer, Offset position) =>
      _interactionPause.pointerDown(pointer, position);
  void onMessageListPointerMove(int pointer, Offset position) =>
      _interactionPause.pointerMove(pointer, position);
  void onMessageListPointerUp(int pointer) =>
      _interactionPause.pointerUp(pointer);

  @readonly
  var _inputText = '';

  @readonly
  var _showSendButton = false;

  @readonly
  var _showEmoteAutocomplete = false;

  @readonly
  var _showMentionAutocomplete = false;

  /// Whether the chat is currently in shared chat mode (based on source-room-id tag presence).
  @readonly
  var _isInSharedChatMode = false;

  /// Whether the participants of the shared chat are being fetched.
  var _isLoadingSharedChat = false;

  /// Channels that were asked about because they wrote without being among the
  /// known participants. Each is asked about once.
  final _lateSharedChannelIds = <String>{};

  bool _isLateSharedChannel(String id) =>
      !_isLoadingSharedChat &&
      !assetsStore.channelIdToUserTwitch.containsKey(id) &&
      _lateSharedChannelIds.add(id);

  /// Whether we're waiting for server acknowledgment of a sent message.
  @readonly
  var _isWaitingForAck = false;

  /// Whether the chat WebSocket is currently connected.
  @readonly
  var _isConnected = false;

  /// Whether we've successfully connected at least once (to distinguish
  /// "connecting" from "disconnected" in the UI).
  @readonly
  var _hasConnected = false;

  /// Whether the text field works before chat has first connected. Set when
  /// someone picks this chat in the middle of typing, to keep their keyboard up.
  @observable
  var canTypeWhileConnecting = false;

  /// The logged-in user's appearance in chat.
  @readonly
  var _userState = const USERSTATE();

  @observable
  var expandChat = false;

  @observable
  IRCMessage? replyingToMessage;

  /// The word being typed, up to the cursor.
  final _emoteSearch = Observable('');

  /// Where the cursor is in the text field. Before the first tap, and after the
  /// app sets the text, there is none, and typing goes on at the end.
  int get _cursor {
    final offset = textController.selection.extentOffset;
    return offset < 0 ? textController.text.length : offset;
  }

  /// Emotes matching the current autocomplete search term. None while a message
  /// is on its way, since picking one would change the text being sent.
  @computed
  List<Emote> get matchingEmotes {
    if (!_showEmoteAutocomplete || _isWaitingForAck) return const [];
    final searchTerm = _emoteSearch.value.toLowerCase();
    if (searchTerm.isEmpty) return const [];

    return [
      ...assetsStore.userEmoteToObject.values,
      ...assetsStore.bttvEmotes,
      ...assetsStore.ffzEmotes,
      ...assetsStore.sevenTVEmotes,
    ].where((emote) => emote.name.toLowerCase().contains(searchTerm)).toList();
  }

  /// Chatters matching the current mention autocomplete search term. None while
  /// a message is on its way, like [matchingEmotes].
  @computed
  List<String> get matchingChatters {
    if (!_showMentionAutocomplete || _isWaitingForAck) return const [];
    final searchTerm = _inputText
        .split(' ')
        .last
        .replaceFirst('@', '')
        .toLowerCase();
    return chatDetailsStore.chatUsers
        .where((chatter) => chatter.contains(searchTerm))
        .toList();
  }

  /// Measured height of the rendered bottom bar (input plus any reply or
  /// autocomplete overlays). The bar reports this via [setBottomBarHeight] so
  /// the message list's bottom padding tracks the bar's *true* height —
  /// including multi-line input growth and OS text scaling, which fixed
  /// per-overlay constants silently undercount.
  final _measuredBottomBarHeight = Observable<double?>(null);

  /// Current bottom bar height, used to dynamically pad the message list so the
  /// bar never overlaps messages. Falls back to the single-line base height
  /// until the real bar reports its first measurement.
  @computed
  double get bottomBarHeight =>
      _measuredBottomBarHeight.value ?? _baseBottomBarHeight;

  /// Reports the bar's real rendered height. Sub-pixel changes are ignored to
  /// avoid needless message-list relayouts.
  void setBottomBarHeight(double height) {
    final current = _measuredBottomBarHeight.value;
    if (current != null && (current - height).abs() < 0.5) return;
    runInAction(() => _measuredBottomBarHeight.value = height);
  }

  ChatStoreBase({
    required this.twitchApi,
    required this.auth,
    required this.chatDetailsStore,
    required this.assetsStore,
    required this.settings,
    required this.channelName,
    required this.channelId,
    required this.displayName,
    this.now = DateTime.now,
    this.onSendFailed,
    SleepTimer? sleepTimer,
  }) : sleepTimer = sleepTimer ?? SleepTimer(),
       _ownsSleepTimer = sleepTimer == null {
    // Create a reaction that will reconnect to chat when logging in or out, or
    // in again. Closing the channel will trigger a reconnect with the new
    // credentials.
    reactions.add(
      reaction((_) => (auth.isLoggedIn, auth.signIns), (_) {
        if (_isLoginRefused) {
          _reconnectNow();
        } else {
          _channel?.sink.close(1000);
        }
      }),
    );

    _lifecycleListener = AppLifecycleListener(
      onShow: () {
        if (_retryTimer != null) {
          _reconnectNow();
        } else if (_isConnected) {
          _checkConnection();
        } else if (_retries > 1) {
          // A try is on its way. Count it as the first of a new round.
          _retries = 1;
          _backoffTime = 0;
        }
      },
    );

    // Prepare muted words once per settings change instead of per message
    // — the filter runs in the IRC hot path (50+ msgs/s in busy channels).
    reactions.add(
      autorun((_) {
        _mutedWords = _buildMutedWords(
          settings.mutedWords,
          matchWholeWord: settings.matchWholeWord,
        );
      }),
    );

    reactions.add(
      reaction(
        (_) => [
          settings.showTwitchEmotes,
          settings.showTwitchBadges,
          settings.show7TVEmotes,
          settings.showBTTVEmotes,
          settings.showBTTVBadges,
          settings.showFFZEmotes,
          settings.showFFZBadges,
        ],
        (_) {
          if (!settings.show7TVEmotes) {
            _sevenTVChannel?.sink.close(1000);
            _pendingSevenTVCallbacks.clear();
          }

          getAssets().then((_) => _listenToSevenTV());
        },
      ),
    );

    // Signing in, allowing Frosty to see every emote, and turning Twitch's
    // emotes on all happen with chat open.
    reactions.add(
      reaction((_) => _whoseMoreEmotes, (_) => _loadMoreUserEmotes()),
    );

    // Start chat delay countdown when toggling video on, cancel when off
    reactions.add(
      reaction((_) => settings.showVideo, (showVideo) {
        if (showVideo && settings.effectiveChatDelay > 0) {
          _startChatDelayCountdown();
        } else if (!showVideo) {
          _flushPendingDelayedCallbacks();
          _cancelChatDelayCountdown();
          _chatDelaySyncCompleted = false;
        }
      }),
    );

    // Start chat delay countdown when chatDelay is set (for auto sync mode)
    // Cancel countdown if delay becomes 0
    reactions.add(
      reaction((_) => settings.effectiveChatDelay, (chatDelay) {
        if (chatDelay == 0) {
          _flushPendingDelayedCallbacks();
          _cancelChatDelayCountdown();
          _chatDelaySyncCompleted = false;
        } else if (settings.autoSyncChatDelay &&
            settings.showVideo &&
            chatDelay > 0 &&
            !_chatDelaySyncCompleted) {
          _startChatDelayCountdown();
        }
      }),
    );

    assetsStore.init();

    _messages.add(IRCMessage.createNotice(message: 'Connecting to chat...'));

    if (settings.showRecentMessages) {
      getRecentMessage().then((_) => connectToChat());
    } else {
      connectToChat();
    }

    // Refresh which channels the user moderates on entry so mod actions reflect
    // status granted/revoked since login. Fire-and-forget, like blocked users.
    if (auth.isLoggedIn) auth.user.refreshModeratedChannels();

    // Tell the scrollController to determine when auto-scroll should be enabled or disabled.
    scrollController.addListener(() {
      // If the scroll position is at the latest message (maximum possible), enable autoscroll.
      // Else if the position is before the latest message (not at the edge), disable autoscroll.
      if (scrollController.position.pixels <= 0) {
        if (!_autoScroll) _follow();
      } else if (scrollController.position.pixels > 0) {
        _autoScroll = false;
      }
    });

    textFieldFocusNode.addListener(() {
      if (textFieldFocusNode.hasFocus) {
        // Hide the emote menu if it is currently shown.
        if (assetsStore.showEmoteMenu) assetsStore.showEmoteMenu = false;
      }

      // Un-expand the chat when unfocusing.
      if (!textFieldFocusNode.hasFocus) expandChat = false;
    });

    // Add a listener to the textfield that will show/hide the autocomplete bar if focused.
    // Will also rebuild the autocomplete bar when typing, refreshing the results as the user types.
    textController.addListener(() {
      _inputText = textController.text;
      runInAction(
        () => _emoteSearch.value = textController.text
            .substring(0, _cursor)
            .split(' ')
            .last,
      );

      _showMentionAutocomplete =
          textFieldFocusNode.hasFocus &&
          textController.text.split(' ').last.startsWith('@');
      _showEmoteAutocomplete =
          !_showMentionAutocomplete &&
          textFieldFocusNode.hasFocus &&
          _emoteSearch.value.isNotEmpty;

      _showSendButton = textController.text.isNotEmpty;
    });
  }

  void _enqueueDelayedCallback(
    Queue<_DelayedCallback> queue,
    void Function() callback,
  ) {
    queue.add(_DelayedCallback(receivedAt: now(), callback: callback));
  }

  void _flushDueDelayedCallbacks() {
    _flushDueDelayedCallbacksForQueue(_pendingChatCallbacks);
    _flushDueDelayedCallbacksForQueue(_pendingSevenTVCallbacks);
  }

  void _flushDueDelayedCallbacksForQueue(Queue<_DelayedCallback> queue) {
    // Measured against the delay as it is now, not as it was on arrival, so a
    // delay that changes meanwhile can't put newer messages before older ones.
    final latest = now().subtract(_chatDelay);
    while (queue.isNotEmpty && !queue.first.receivedAt.isAfter(latest)) {
      queue.removeFirst().callback();
    }
  }

  void _flushPendingDelayedCallbacks() {
    _flushPendingDelayedCallbacksForQueue(_pendingChatCallbacks);
    _flushPendingDelayedCallbacksForQueue(_pendingSevenTVCallbacks);
  }

  void _flushPendingDelayedCallbacksForQueue(Queue<_DelayedCallback> queue) {
    if (queue.isEmpty) return;

    final pendingCallbacks = List<_DelayedCallback>.from(queue);
    queue.clear();

    for (final delayedCallback in pendingCallbacks) {
      delayedCallback.callback();
    }
  }

  /// Handle and process the provided string-representation of the IRC data.
  ///
  /// If a message, parses the IRC data into an [IRCMessage] and handles it based on the [Command].
  /// Else if a PING request, sends back the PONG to keep the connection alive.
  @action
  void _handleIRCData(String data) {
    // The IRC data can contain more than one message separated by CRLF.
    // To account for this, split by CRLF, then loop and process each message.
    for (final message in data.trimRight().split('\r\n')) {
      // debugPrint('$message\n');
      if (message == _serverReconnectNotice) {
        // Twitch is about to close the socket for maintenance — close it
        // ourselves so the existing onDone path reconnects with no backoff
        // (first retry is immediate) instead of waiting for the server to
        // drop us mid-message.
        _channel?.sink.close(1000);
        continue;
      }

      if (_loginRefusedNotices.contains(message)) {
        _isLoginRefused = true;
        _channel?.sink.close(1000);
        continue;
      }

      if (message.startsWith('@')) {
        // Parse defensively: a single malformed message must never abort the
        // loop, or one bad frame would drop every other message batched with
        // it (e.g. an entire recent-messages backlog). Skip and keep going.
        final IRCMessage parsedIRCMessage;
        try {
          parsedIRCMessage = IRCMessage.fromString(
            message,
            userLogin: auth.user.details?.login,
          );
        } catch (e) {
          debugPrint('Failed to parse IRC message: $e');
          continue;
        }

        if (parsedIRCMessage.user != null) {
          chatDetailsStore.chatUsers.add(parsedIRCMessage.user!);
        }

        // Check if this is a rejection notice for a pending message. Comes
        // before the filters, so a muted word in the reason can't make a
        // rejected message look sent.
        if (parsedIRCMessage.command == Command.notice &&
            _isWaitingForAck &&
            _rejectionMsgIds.contains(parsedIRCMessage.tags['msg-id'])) {
          _failSend(parsedIRCMessage.message);
        }

        // Filter messages from any blocked users if not a moderator or not the channel owner.
        if (_isBlocked(parsedIRCMessage.user)) continue;

        // Filter messages containing any muted words, but only what people
        // write: a notice or a ban is news from the server. Must use `continue`
        // (not `return`) — a single IRC frame can batch many messages, and
        // returning would drop the rest of the frame with the matched one.
        final isFromPerson =
            parsedIRCMessage.command == Command.privateMessage ||
            parsedIRCMessage.command == Command.userNotice;
        if (isFromPerson && _isMuted(parsedIRCMessage.message)) continue;

        // A reply would bring back what the two filters above hid.
        final tags = parsedIRCMessage.tags;
        if (tags['reply-parent-msg-body'] case final quote?
            when _isMuted(quote) ||
                _isBlocked(tags['reply-parent-user-login'])) {
          tags.removeWhere((tag, _) => tag.startsWith('reply-parent-'));
        }

        switch (parsedIRCMessage.command) {
          case Command.privateMessage:
          case Command.notice:
          case Command.userNotice:
            // Update shared chat mode based on source-room-id tag presence.
            // Only PRIVMSG reliably carries this tag for the session's
            // duration — NOTICE/USERNOTICE (subs, raids, announcements)
            // don't always, so gating on those too would flap this flag off
            // and on within a single live session (now visibly, since the
            // shared chat bubble bar reads it — previously this only risked
            // a redundant asset refetch, guarded below).
            if (parsedIRCMessage.command == Command.privateMessage) {
              final wasShared = _isInSharedChatMode;
              final sourceId = parsedIRCMessage.tags['source-room-id'];
              _isInSharedChatMode = sourceId != null;
              if (!_isInSharedChatMode) _lateSharedChannelIds.clear();
              // On transition into shared chat mode, or when a channel joined
              // it later, fetch assets for participants.
              if (_isInSharedChatMode &&
                  (!wasShared || _isLateSharedChannel(sourceId!))) {
                _isLoadingSharedChat = true;
                assetsStore
                    .fetchSharedChatAssets(
                      channelId: channelId,
                      headers: auth.headersTwitch,
                      onEmoteError: (error) {
                        debugPrint(error.toString());
                        return <Emote>[];
                      },
                      onBadgeError: (error) {
                        debugPrint(error.toString());
                        return <String, ChatBadge>{};
                      },
                      showTwitchEmotes: settings.showTwitchEmotes,
                      showTwitchBadges: settings.showTwitchBadges,
                      show7TVEmotes: settings.show7TVEmotes,
                      showBTTVEmotes: settings.showBTTVEmotes,
                      showFFZEmotes: settings.showFFZEmotes,
                      showFFZBadges: settings.showFFZBadges,
                    )
                    .whenComplete(() => _isLoadingSharedChat = false);
              } else if (wasShared &&
                  !_isInSharedChatMode &&
                  assetsStore.hasLoadedSharedChatAssets) {
                // On leaving shared chat, drop the participants' merged emotes and
                // badges and restore just this channel's assets — otherwise the
                // other streamer's emote set and badges linger (#522). Guarded on
                // having actually loaded shared assets so a flapping tag can't
                // trigger redundant refetches.
                assetsStore.resetSharedChatAssets();
                getAssets();
              }
            }
            messageBuffer.add(parsedIRCMessage);
            break;
          case Command.clearChat:
            // Track the banned/timed-out user so the chat can offer an unban
            // action only when applicable. target-user-id is absent for a
            // whole-chat clear.
            final clearedUserId = parsedIRCMessage.tags['target-user-id'];
            if (clearedUserId != null) {
              final banDuration = parsedIRCMessage.tags['ban-duration'];
              final seconds = banDuration != null
                  ? int.tryParse(banDuration)
                  : null;
              // One from recent messages began when it was sent. A live one
              // begins now, whatever the phone's clock says.
              final sentAt = parsedIRCMessage.tags['historical'] == '1'
                  ? int.tryParse(parsedIRCMessage.tags['tmi-sent-ts'] ?? '')
                  : null;
              if (seconds != null) {
                _bannedUserTracker.recordTimeout(
                  clearedUserId,
                  Duration(seconds: seconds),
                  sentAt != null
                      ? DateTime.fromMillisecondsSinceEpoch(sentAt)
                      : now(),
                );
              } else {
                _bannedUserTracker.recordBan(clearedUserId);
              }
            }
            IRCMessage.clearChat(
              messages: _messages,
              bufferedMessages: messageBuffer,
              ircMessage: parsedIRCMessage,
            );
            // clearChat marks messages in place, which doesn't notify the
            // observable list; reassign so renderMessages recomputes and the
            // ban/timeout strike-through shows without waiting for the next
            // message.
            _messages = _messages.toList().asObservable();
            break;
          case Command.clearMessage:
            IRCMessage.clearMessage(
              messages: _messages,
              bufferedMessages: messageBuffer,
              ircMessage: parsedIRCMessage,
            );
            // Same as clearChat: force a re-render so the deleted message
            // updates immediately rather than on the next incoming message.
            _messages = _messages.toList().asObservable();
            break;
          case Command.roomState:
            chatDetailsStore.roomState = chatDetailsStore.roomState
                .fromIRCMessage(parsedIRCMessage);
            continue;
          case Command.userState:
            _userState = _userState.fromIRCMessage(parsedIRCMessage);

            // A USERSTATE following our PRIVMSG confirms the send. Finalize
            // regardless of whether a local echo was pre-built — gating this on
            // `toSend` left the player stuck "sending" (and firing a false
            // "may not have been sent") whenever the message went out before
            // this session's first USERSTATE populated `_userState`.
            //
            // Joining gets a USERSTATE too, without the id a message gets. It
            // must not confirm a message sent right after connecting.
            final sentId = parsedIRCMessage.tags['id'];
            final isForJoining = sentId == null && !_hasJoinUserState;
            _hasJoinUserState = true;
            if (_isWaitingForAck && !isForJoining) _finalizeSend(sentId);
            break;
          case Command.globalUserState:
            final setIds = parsedIRCMessage.tags['emote-sets']?.split(',');
            if (setIds != null) {
              assetsStore.userEmotesFuture(
                emoteSets: setIds,
                headers: auth.headersTwitch,
                onError: (error) {
                  debugPrint(error.toString());
                  return <Emote>[];
                },
              );
            }
            _loadMoreUserEmotes();
            continue;
          case Command.none:
            debugPrint('Unknown command: ${parsedIRCMessage.command}');
            continue;
        }

        if (!_autoScroll) {
          // Someone reading back must not be moved, so missed messages wait. To
          // prevent a memory leak the oldest of them go, which are also the
          // first to go once everything is let in.
          if (scrollController.hasClients) {
            if (messageBuffer.length > _messageLimit) {
              messageBuffer.removeRange(0, _messagesToRemove);
            }
          } else if (messageBuffer.length >= _messagesToRemove) {
            // Not on the screen itself, but part of the merged view.
            _messages.addAll(messageBuffer);
            messageBuffer.clear();
          }
        }

        // If the message limit is reached, remove the oldest messages.
        if (_messages.length >= _messageLimit) {
          _messages = _messages
              .sublist(_messages.length - _messageLimit + _messagesToRemove)
              .asObservable();
        }
      } else if (message == 'PING :tmi.twitch.tv') {
        _channel?.sink.add('PONG :tmi.twitch.tv');
        continue;
      } else if (_awaitedPong != null &&
          message.contains(' PONG ') &&
          message.endsWith(_awaitedPong!)) {
        _awaitedPong = null;
      } else if (message.endsWith(' PONG tmi.twitch.tv :$_returnPing')) {
        _returnPingTimer?.cancel();
      } else if (message.contains('Welcome, GLHF!')) {
        _welcomeTimer?.cancel();
        messageBuffer.add(
          IRCMessage.createNotice(
            message:
                "Welcome to ${getReadableName(displayName, channelName)}'s chat!",
          ),
        );

        // Activate the message buffer.
        // Cancel any existing timer before creating a new one to prevent duplicates on reconnect.
        _messageBufferTimer?.cancel();
        // Create a timer that will add messages from the buffer every 200 milliseconds.
        _messageBufferTimer = Timer.periodic(
          const Duration(milliseconds: 200),
          (timer) => addMessages(),
        );

        // Set up 7TV real-time listener (the first connection's assets are
        // already fetched in connectToChat)
        _listenToSevenTV();

        if (_shouldRefetchAssets) {
          _shouldRefetchAssets = false;
          _fetchAssets();
        }

        // Transform reconnect message to summary on successful connection
        if (_reconnectMessage != null && _reconnectStartTime != null) {
          final elapsed = now().difference(_reconnectStartTime!).inSeconds;
          final attempts = _retries;
          _replaceLine(
            _reconnectMessage,
            IRCMessage.createNotice(
              message:
                  'Reconnected ($attempts ${attempts == 1 ? 'attempt' : 'attempts'}, ${elapsed}s)',
            ),
          );
        }
        _reconnectMessage = null;
        _reconnectStartTime = null;

        // Reset exponential backoff if successfully connected.
        _retries = 0;
        _backoffTime = 0;

        // Mark connection as established for UI
        _isConnected = true;
        _hasConnected = true;
      }
    }
  }

  /// The signed-in user, when Frosty may see every emote they have and shows
  /// Twitch's.
  String? get _whoseMoreEmotes =>
      settings.showTwitchEmotes && auth.isAllowed(TwitchFeature.everyEmote)
      ? auth.user.details?.id
      : null;

  /// Loads the user's emotes that Twitch leaves out of the emote sets it lists
  /// on every connection. Someone who didn't allow that keeps those sets.
  void _loadMoreUserEmotes({bool force = false}) {
    final userId = _whoseMoreEmotes;
    if (userId == null) return;
    assetsStore.loadMoreUserEmotes(
      userId: userId,
      channelId: channelId,
      isStillWanted: () => auth.user.details?.id == userId,
      force: force,
    );
  }

  /// Fetches everything again because the user asked for it.
  Future<void> refreshAssets() {
    _loadMoreUserEmotes(force: true);
    return getAssets();
  }

  // Fetch the assets used in chat including badges and emotes.
  @action
  Future<void> getAssets() async {
    // Prepare common error handlers to avoid repetition.
    List<Emote> onEmoteError(dynamic error) {
      debugPrint(error.toString());
      return <Emote>[];
    }

    // Returns a Map, not a List: this is attached via `.catchError` to the
    // `getBadgesChannel` future (a Future<Map<String, ChatBadge>>), so the
    // handler must return that type or Dart throws at runtime.
    Map<String, ChatBadge> onBadgeError(dynamic error) {
      debugPrint(error.toString());
      return <String, ChatBadge>{};
    }

    final baseAssets = assetsStore.assetsFuture(
      channelId: channelId,
      headers: auth.headersTwitch,
      onEmoteError: onEmoteError,
      onBadgeError: onBadgeError,
      showTwitchEmotes: settings.showTwitchEmotes,
      showTwitchBadges: settings.showTwitchBadges,
      show7TVEmotes: settings.show7TVEmotes,
      showBTTVEmotes: settings.showBTTVEmotes,
      showBTTVBadges: settings.showBTTVBadges,
      showFFZEmotes: settings.showFFZEmotes,
      showFFZBadges: settings.showFFZBadges,
    );

    // If shared chat mode is active, also refresh participant assets in parallel.
    if (_isInSharedChatMode) {
      final sharedAssets = assetsStore.fetchSharedChatAssets(
        channelId: channelId,
        headers: auth.headersTwitch,
        onEmoteError: onEmoteError,
        onBadgeError: onBadgeError,
        showTwitchEmotes: settings.showTwitchEmotes,
        showTwitchBadges: settings.showTwitchBadges,
        show7TVEmotes: settings.show7TVEmotes,
        showBTTVEmotes: settings.showBTTVEmotes,
        showFFZEmotes: settings.showFFZEmotes,
        showFFZBadges: settings.showFFZBadges,
        force: true,
      );
      await Future.wait([baseAssets, sharedAssets]);
    } else {
      await baseAssets;
    }
  }

  /// Re-enables [_autoScroll] and jumps to the latest message.
  @action
  void resumeScroll() {
    _follow();

    // Jump to the latest message (bottom of the list/chat).
    scrollController.jumpTo(0);

    // Add a post frame callback in the event a messages is added at the same time.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scrollController.jumpTo(0);
    });
  }

  /// Goes along with the latest message again, and shows what waited. Before the
  /// first welcome no timer does that yet.
  @action
  void _follow() {
    _autoScroll = true;
    _showBufferedMessages();
  }

  Future<void> _fetchAssets() async {
    try {
      await getAssets();
    } catch (e) {
      debugPrint('Failed to fetch chat assets: $e');
    }
    // Chat was welcomed before the emote set was known.
    if (_isConnected && _sevenTVChannel == null) _listenToSevenTV();
  }

  void _listenToSevenTV() {
    final emoteSetId = assetsStore.sevenTvEmoteSetId;
    if (!settings.show7TVEmotes || emoteSetId == null || _shouldDisconnect) {
      return;
    }
    listenToSevenTVEmoteSet(emoteSetId: emoteSetId);
  }

  /// Opens the 7TV line again after 1, 2, 4 and up to 256 seconds. 7TV closes
  /// every line when it restarts. While chat itself is away nothing is tried,
  /// since its welcome opens the line anyway.
  void _retrySevenTV() {
    if (_sevenTVGreetedAt case final greetedAt?
        when now().difference(greetedAt) > const Duration(minutes: 1)) {
      _sevenTVRetries = 0;
    }
    final wait = Duration(seconds: 1 << min(_sevenTVRetries, 8));
    _sevenTVRetries++;
    _sevenTVRetryTimer = Timer(wait, () {
      if (_isConnected) _listenToSevenTV();
    });
  }

  @action
  void listenToSevenTVEmoteSet({required String emoteSetId}) {
    final subscribePayload = SevenTVEvent(
      op: 35,
      d: SevenTVEventData(
        type: 'emote_set.update',
        condition: {'object_id': emoteSetId},
      ),
    );

    // Closing the old line must not look like losing it.
    _sevenTVChannelListener?.cancel();
    _sevenTVRetryTimer?.cancel();
    _sevenTVChannel?.sink.close(1000);
    _sevenTVGreetedAt = null;
    _sevenTVChannel = IOWebSocketChannel.connect(
      Uri.parse(sevenTVEventsUrl),
      pingInterval: _pingInterval,
      // Dart's default client, made here so tests can point it at a local server.
      customClient: HttpClient(),
    );

    // Its error reaches the listener below too.
    _sevenTVChannel?.ready.ignore();

    void listener(dynamic data) {
      // debugPrint(data);
      final decoded = jsonDecode(data);

      final event = SevenTVEvent.fromJson(decoded);

      final body = event.d.body;
      if (event.d.type != 'emote_set.update' || body == null) return;

      final actor = switch (body.actor) {
        final actor? => getReadableName(actor.displayName, actor.username),
        null => 'Someone',
      };
      void say(String what) =>
          messageBuffer.add(IRCMessage.createNotice(message: '$actor $what'));

      // Removed ones go first, so one can make way for another with its name.
      for (final pulled in body.pulled ?? const <SevenTVEventUpdatedEmote>[]) {
        final emote = pulled.oldValue;
        if (emote == null) continue;
        assetsStore.removeChannelEmote(emote.name);
        say('removed 7TV emote "${emote.name}" from chat');
      }
      final renamed = [
        for (final (:from, :to) in body.renames)
          if (assetsStore.emoteToObject[from] case final emote?
              when emote.type == EmoteType.sevenTVChannel)
            (emote: emote, to: to),
      ];
      // All old names go before the first new one, so two can swap names.
      for (final (:emote, to: _) in renamed) {
        assetsStore.removeChannelEmote(emote.name);
      }
      for (final (:emote, :to) in renamed) {
        final realName = emote.realName ?? emote.name;
        assetsStore.addChannelEmote(
          Emote(
            name: to,
            realName: realName == to ? null : realName,
            width: emote.width,
            height: emote.height,
            zeroWidth: emote.zeroWidth,
            url: emote.url,
            type: emote.type,
            ownerDisplayName: emote.ownerDisplayName,
            ownerUsername: emote.ownerUsername,
          ),
        );
        say('renamed 7TV emote "${emote.name}" to "$to"');
      }
      for (final pushed in body.pushed ?? const <SevenTVEventUpdatedEmote>[]) {
        if (pushed.value == null) continue;
        final emote = Emote.from7TV(pushed.value!, EmoteType.sevenTVChannel);
        assetsStore.addChannelEmote(emote);
        say('added 7TV emote "${emote.name}" to chat');
      }
    }

    _sevenTVChannelListener = _sevenTVChannel?.stream.listen(
      (data) {
        _sevenTVGreetedAt ??= now();
        _isSevenTVOutageReported = false;
        if (!_hasActiveChatDelay) {
          listener(data);
        } else {
          _enqueueDelayedCallback(
            _pendingSevenTVCallbacks,
            () => listener(data),
          );
        }
      },
      onError: (error) {
        debugPrint('7TV events error: ${error.toString()}');
        // An outage is reported once, not on every try.
        if (_isSevenTVOutageReported) return;
        _isSevenTVOutageReported = true;
        FirebaseCrashlytics.instance.recordError(
          error,
          StackTrace.current,
          reason: '7TV WebSocket error, channel=$channelName',
        );
      },
      onDone: () {
        debugPrint('7TV events done');
        _retrySevenTV();
      },
    );

    _sevenTVChannel?.sink.add(jsonEncode(subscribePayload));
  }

  @action
  Future<void> connectToChat({bool isReconnect = false}) async {
    // The channel can close while its recent messages load.
    if (_shouldDisconnect) return;

    _retryTimer?.cancel();
    _retryTimer = null;
    _returnPingTimer?.cancel();
    _isLoginRefused = false;

    FirebaseCrashlytics.instance.setCustomKey('channel', channelName);

    // Fetch assets first so they're available for all messages. After that,
    // only once chat is back, so an outage doesn't ask for them on every try.
    _shouldRefetchAssets = _channel != null;
    if (!_shouldRefetchAssets) _fetchAssets();

    // A message in flight can't be confirmed on another connection.
    _settleUnconfirmedSend();
    _hasJoinUserState = false;

    // Anything sent before Twitch welcomes the new connection would be held
    // back and go out later, after the user was told it wasn't sent.
    _isConnected = false;

    // Cancel existing listener to prevent duplicate message processing
    _channelListener?.cancel();

    _channel?.sink.close(1000);
    _channel = IOWebSocketChannel.connect(
      Uri.parse(twitchChatUrl),
      pingInterval: _pingInterval,
      customClient: HttpClient(),
    );
    // The listener below gets the same error and reports it. Unhandled here, it
    // would be reported a second time.
    _channel?.ready.ignore();

    _welcomeTimer?.cancel();
    _welcomeTimer = Timer(_welcomeTimeout, () {
      _channelListener?.cancel();
      _channel?.sink.close(1000);
      _handleDisconnect();
    });

    // Only show chat delay countdown on initial connection or video toggle, not on reconnects
    if (!isReconnect && _hasActiveChatDelay) {
      _startChatDelayCountdown();
    }

    // Listen for new messages and forward them to the handler.
    _channelListener = _channel?.stream.listen(
      (data) {
        final dataStr = data.toString();

        // No active delay: process the whole frame immediately.
        if (!_hasActiveChatDelay) {
          _handleIRCData(dataStr);
          return;
        }

        // Dispatch each line individually so a bypass-eligible control message
        // isn't dragged behind the delay by chat lines batched in the same
        // frame — and, conversely, so a delayed chat line can't hold up a
        // PING/USERSTATE that shares the frame.
        for (final line in dataStr.split('\r\n')) {
          final trimmed = line.trimRight();
          if (trimmed.isEmpty) continue;
          if (_lineShouldBypassDelay(trimmed)) {
            _handleIRCData(trimmed);
          } else {
            _enqueueDelayedCallback(
              _pendingChatCallbacks,
              () => _handleIRCData(trimmed),
            );
          }
        }
      },
      onError: (error) {
        debugPrint('Chat error: ${error.toString()}');
        // An outage is reported by its quick tries, not every 30 seconds.
        if (_retries > _maxRetries) return;
        FirebaseCrashlytics.instance.recordError(
          error,
          StackTrace.current,
          reason: 'IRC WebSocket error, channel=$channelName',
        );
      },
      onDone: _handleDisconnect,
    );

    // The nickname for the connecting user. 'justinfan888' is the Twitch default if not logged in.
    final login = auth.isLoggedIn ? auth.user.details?.login : 'justinfan888';
    // A logout that failed offline clears the user but not the login state.
    // Never welcomed, this connection makes way for the next try.
    if (login == null) return;

    // The list of messages sent to the IRC WebSocket channel to connect and join.
    final commands = [
      // Request the tags and commands capabilities.
      // This will display tags containing metadata along with each IRC message.
      'CAP REQ :twitch.tv/tags twitch.tv/commands',

      // The OAuth token in order to connect, default or user token.
      'PASS oauth:${auth.token}',

      'NICK $login',

      // Join the desired channel's room.
      'JOIN #$channelName',
    ];

    // Send each command in order.
    for (final command in commands) {
      _channel?.sink.add(command);
    }
  }

  /// Cleans up after a connection that ended, and plans the next one.
  @action
  void _handleDisconnect() {
    _welcomeTimer?.cancel();
    _returnPingTimer?.cancel();

    // Mark connection as disconnected for UI
    _isConnected = false;

    // Cancel chat delay countdown when disconnecting
    _cancelChatDelayCountdown();
    _chatDelaySyncCompleted = false;

    // Any in-flight message is unrecoverable across a disconnect, so
    // don't leave the user blocked waiting for an ack that will never
    // arrive.
    _settleUnconfirmedSend();

    if (_shouldDisconnect) {
      _sevenTVChannel?.sink.close(1000);
      return;
    }

    if (_isLoginRefused) {
      _showDisconnected('Twitch refused your login. Please log in again.');
      return;
    }

    _scheduleRetry();
  }

  /// Waits for the next try: five quick ones, then a slow one every
  /// [_slowRetryInterval] for as long as the channel is open.
  void _scheduleRetry() {
    // Increment the retry count.
    _retries++;

    if (_retries > _maxRetries) {
      if (_retries == _maxRetries + 1) {
        FirebaseCrashlytics.instance.log(
          'WebSocket reconnection failed after $_maxRetries attempts, channel=$channelName',
        );
        _showDisconnected('Chat disconnected. Please check your connection.');
      }
      _retryTimer = Timer(
        _slowRetryInterval,
        () => connectToChat(isReconnect: true),
      );
      return;
    }

    FirebaseCrashlytics.instance.log(
      'WebSocket reconnecting: attempt $_retries/$_maxRetries, channel=$channelName',
    );

    // Start exponential backoff only after first failed attempt (capped at 8s).
    // First retry is immediate to catch brief network hiccups.
    if (_retries > 1) {
      final newBackoff = _backoffTime == 0 ? 1 : _backoffTime * 2;
      _backoffTime = newBackoff > 8 ? 8 : newBackoff;
    }

    var remainingSeconds = _backoffTime;
    void showCountdown() => _updateReconnectMessage(
      'Reconnecting in ${remainingSeconds}s... (attempt $_retries of $_maxRetries)',
    );
    void attempt() {
      _updateReconnectMessage(
        'Reconnecting... (attempt $_retries of $_maxRetries)',
      );
      connectToChat(isReconnect: true);
    }

    if (remainingSeconds == 0) return attempt();

    showCountdown();
    _retryTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      remainingSeconds--;
      if (remainingSeconds > 0) {
        showCountdown();
      } else {
        attempt();
      }
    });
  }

  /// Cuts any wait short and starts a new round of quick tries.
  @action
  void _reconnectNow() {
    _retries = 0;
    _backoffTime = 0;
    _reconnectStartTime = now();
    _scheduleRetry();
  }

  /// Replaces the connection if it died while the app was in the background.
  /// Its own ping would take up to two minutes to notice.
  void _checkConnection() {
    _channel?.sink.add('PING :$_returnPing');
    _returnPingTimer?.cancel();
    _returnPingTimer = Timer(_returnPingTimeout, () {
      // A message on its way gets its full time, and then checks for itself.
      if (_isWaitingForAck && _awaitedPong != null) return;
      connectToChat(isReconnect: true);
    });
  }

  /// Updates the single reconnect message in place, or adds it if first time.
  void _updateReconnectMessage(String text) {
    final msg = IRCMessage.createNotice(message: text);
    _reconnectStartTime ??= now(); // Record when reconnection started
    // Not there the first time, or lost (e.g., message limit cleanup)
    if (!_replaceLine(_reconnectMessage, msg)) _addLine(msg);
    _reconnectMessage = msg;
  }

  /// Says that chat is down in [text], with a button to try at once. The notice
  /// takes the place of the reconnect message, and goes away the same way.
  void _showDisconnected(String text) {
    _reconnectStartTime ??= now();
    final msg = IRCMessage.createNotice(
      message: text,
      actionCallback: _reconnectNow,
      actionLabel: 'Reconnect',
    );
    _showBufferedMessages();
    // At the bottom, where it is seen, unless that moves someone reading back.
    if (!_isHeld || !_replaceLine(_reconnectMessage, msg)) {
      _messages.remove(_reconnectMessage);
      _addLine(msg);
    }
    _reconnectMessage = msg;
  }

  @action
  void addMessages() {
    _flushDueDelayedCallbacks();
    _showBufferedMessages();
  }

  /// Whether the list may not move, because the person is reading back or
  /// touches it. That keeps a pressed message in place (and alive) for the
  /// duration of a long-press.
  bool get _isHeld => !_autoScroll || _interactionPause.isPaused;

  void _showBufferedMessages() {
    if (_isHeld) return;

    if (_endedCountdownMessage != null) {
      _messages.remove(_endedCountdownMessage);
      _endedCountdownMessage = null;
    }
    if (messageBuffer.isEmpty) return;

    _messages.addAll(messageBuffer);
    messageBuffer.clear();
  }

  /// Adds a [line] of the app's own below everything that came before it. It
  /// shows at once, or waits with the rest while the list may not move.
  void _addLine(IRCMessage line) {
    _showBufferedMessages();
    (_isHeld ? messageBuffer : _messages).add(line);
  }

  /// Puts [line] in the place of [old], wherever that is. False when it is gone.
  bool _replaceLine(IRCMessage? old, IRCMessage line) {
    if (old == null) return false;
    for (final list in [_messages, messageBuffer]) {
      final index = list.lastIndexOf(old);
      if (index == -1) continue;
      list[index] = line;
      return true;
    }
    return false;
  }

  /// Cancels the chat delay countdown and removes the countdown message.
  @action
  void _cancelChatDelayCountdown() {
    _chatDelayCountdownTimer?.cancel();
    _chatDelayCountdownTimer = null;

    final message = _countdownMessage;
    if (message == null) return;
    _countdownMessage = null;
    if (messageBuffer.remove(message)) return;
    if (_isHeld) {
      _endedCountdownMessage = message;
    } else {
      _messages.remove(message);
    }
  }

  /// Starts and manages the chat delay countdown message.
  @action
  void _startChatDelayCountdown() {
    // Cancel any existing countdown first (prevents duplicate messages)
    _cancelChatDelayCountdown();

    var remainingSeconds = _chatDelay.inSeconds;
    if (remainingSeconds == 0) {
      _chatDelaySyncCompleted = true;
      return;
    }

    // Create and store reference to the countdown message
    _countdownMessage = IRCMessage.createNotice(
      message: 'Chat will sync in ${remainingSeconds}s...',
    );
    _addLine(_countdownMessage!);

    // Update countdown every second
    _chatDelayCountdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      remainingSeconds--;

      // Use runInAction for proper MobX reactivity in async callbacks
      runInAction(() {
        if (remainingSeconds == 0) {
          _cancelChatDelayCountdown();
          _chatDelaySyncCompleted = true;
          return;
        }

        final message = IRCMessage.createNotice(
          message: 'Chat will sync in ${remainingSeconds}s...',
        );
        if (_replaceLine(_countdownMessage, message)) {
          _countdownMessage = message;
        } else {
          // Gone (e.g., message limit cleanup)
          _cancelChatDelayCountdown();
        }
      });
    });
  }

  /// Sends the given string message by the logged-in user and adds it to [_messages].
  @action
  void sendMessage(String message) {
    // Do not send if the message is blank/empty.
    if (message.trim().isEmpty) return;

    // Prevent double-sending while waiting for server acknowledgment
    if (_isWaitingForAck) {
      HapticFeedback.mediumImpact();
      updateNotification('Please wait, sending previous message...');
      return;
    }

    if (!_isConnected || _channel?.closeCode != null) {
      messageBuffer.add(
        IRCMessage.createNotice(
          message:
              'Cannot send message - chat is disconnected. Reconnecting...',
        ),
      );
      return;
    }

    // Typing stops there, but emotes from the menu can go past it.
    if (message.runes.length > maxMessageLength) {
      HapticFeedback.mediumImpact();
      updateNotification('Messages can have up to $maxMessageLength characters');
      return;
    }

    final text = message.replaceAll(_lineBreaks, ' ');

    // Set waiting state for UI feedback
    _isWaitingForAck = true;

    _sentReply = replyingToMessage;
    final replyParent = _replyParent;

    // Send the message to the IRC chat room.
    _channel?.sink.add(
      '${replyParent != null ? '@reply-parent-msg-id=${replyParent.tags['id']} ' : ''}PRIVMSG #$channelName :$text',
    );
    _awaitedPong = 'sent-${++_pingCount}';
    _channel?.sink.add('PING :$_awaitedPong');

    // Text field and reply state cleared on USERSTATE confirmation (not optimistically)
    // to preserve message text if Twitch rejects it (e.g., slow mode)

    // Fallback in case the confirming USERSTATE never arrives. Twitch can omit
    // or drop the USERSTATE that acknowledges a send — intermittently, and more
    // often under a long chat delay — even though the message was delivered.
    // On a live connection, one that has answered our PING since, a missing ack
    // is therefore NOT evidence of failure, so rather than cry wolf with a "may
    // not have been sent" error (which pushes the user to resend and
    // double-post), optimistically finalize the send: render the local echo and
    // clear the pending state. Genuine rejections almost always arrive first —
    // the rejection NOTICE bypasses the chat delay, so it lands well within this
    // window and clears the pending send before the timeout. A rejection
    // arriving after the timeout has finalized is treated as sent (the echo
    // stays), an accepted edge given how early NOTICEs arrive. Scaled by the
    // chat delay so a legitimately delayed USERSTATE is given time to land.
    _sendingTimeoutTimer?.cancel();
    _sendingTimeoutTimer = Timer(const Duration(seconds: 10) + _chatDelay, () {
      if (_shouldDisconnect || !_isWaitingForAck) return;
      final isLineDead = _awaitedPong != null;
      _settleUnconfirmedSend();
      // Sending again would go nowhere until the WebSocket's own ping notices,
      // up to two minutes later.
      if (isLineDead) connectToChat(isReconnect: true);
    });

    // Build the optimistic local echo from the current USERSTATE. If the
    // message is sent before this session's first USERSTATE arrives,
    // _buildLocalEcho returns null and the echo is built later, when the
    // confirming USERSTATE lands (see the Command.userState handler). The raw
    // text is retained so that deferred build is possible.
    _pendingSentMessageText = text;
    _sentInput = message;
    _addedWhileSending = '';
    toSend = _buildLocalEcho(text);
  }

  /// Ends a send that Twitch neither confirmed nor rejected. It counts as sent
  /// only if the server has answered on the same connection since.
  @action
  void _settleUnconfirmedSend() {
    if (!_isWaitingForAck) return;
    if (_awaitedPong == null) {
      _finalizeSend(null);
    } else {
      _failSend("Your message wasn't sent. It's still in the text box.");
    }
  }

  /// Clears the pending send but leaves the text field for another try, and
  /// says [reason] above it.
  void _failSend(String? reason) {
    _sendingTimeoutTimer?.cancel();
    _isWaitingForAck = false;
    toSend = null;
    // Drop the retained text so a later USERSTATE can't render the failed
    // message as a deferred echo.
    _pendingSentMessageText = null;

    if (reason != null) {
      HapticFeedback.heavyImpact();
      (onSendFailed ?? updateNotification)(reason);
    }
  }

  /// Renders the pending outgoing message's local echo (building it lazily if
  /// it couldn't be built at send time) and clears all send-pending state.
  /// Shared by the USERSTATE confirmation and the optimistic timeout fallback.
  /// [serverMessageId] is the `id` tag from the confirming USERSTATE, or null
  /// when finalizing optimistically without one.
  void _finalizeSend(String? serverMessageId) {
    toSend ??= _pendingSentMessageText != null
        ? _buildLocalEcho(_pendingSentMessageText!)
        : null;
    if (toSend != null) {
      // Prefer the server id; fall back to any id already set, then a local one.
      toSend!.tags['id'] =
          serverMessageId ??
          toSend!.tags['id'] ??
          '$_localIdPrefix${now().millisecondsSinceEpoch}';
      messageBuffer.add(toSend!);
      toSend = null;
    }
    _pendingSentMessageText = null;
    _sendingTimeoutTimer?.cancel();
    _isWaitingForAck = false;
    _clearSentInput();
    if (identical(replyingToMessage, _sentReply)) replyingToMessage = null;
    _sentReply = null;
  }

  /// Takes the sent message out of the text field, but not an emote picked
  /// since. Any other text was put there in its place, and stays.
  void _clearSentInput() {
    if (textController.text == '$_sentInput$_addedWhileSending') {
      textController.text = _addedWhileSending.trimLeft();
    }
  }

  /// Puts [text] in the text field in place of what is typed there. It goes
  /// behind a message on its way, which Twitch may still refuse.
  void replaceInput(String text) {
    if (!_isWaitingForAck) {
      textController.text = text;
      return;
    }
    final added = ' $text';
    _addedWhileSending += added;
    textController.text += added;
  }

  /// Builds the optimistic local echo of an outgoing [message] from the current
  /// USERSTATE, or null if no USERSTATE has been received yet this session
  /// (the echo can't be rendered without the user's badges/color/display-name).
  IRCMessage? _buildLocalEcho(String message) {
    final parent = _replyParent;
    var userStateString = _userState.raw;
    if (userStateString == null) return null;

    // A USERSTATE comes from the server. Say who wrote this message, so a ban or
    // a timeout can mark it.
    if (auth.user.details?.login case final login?) {
      userStateString = userStateString.replaceFirst(
        ' :tmi.twitch.tv ',
        ' :$login!$login@$login.tmi.twitch.tv ',
      );
    }

    // Twitch puts the name in front of every reply, and it is left out again
    // when the message is drawn.
    final displayName = parent?.tags['display-name'];
    final parentName = displayName == null || displayName.isEmpty
        ? parent?.user
        : displayName;
    final mention = parentName != null ? '@$parentName ' : '';

    if (message == '/me' || message.startsWith('/me ')) {
      userStateString +=
          ' :\x01ACTION $mention${message.replaceRange(0, 3, '').trim()}\x01';
    } else {
      userStateString += ' :$mention${message.trim()}';
    }

    final userChatMessage = IRCMessage.fromString(userStateString);
    userChatMessage.localEmotes?.addAll(assetsStore.userEmoteToObject);
    if (auth.isLoggedIn && auth.user.details != null) {
      userChatMessage.tags['user-id'] = auth.user.details!.id;
    }

    if (parent != null) {
      userChatMessage.tags['reply-parent-msg-id'] = parent.tags['id']!;
      if (parentName != null) {
        userChatMessage.tags['reply-parent-display-name'] = parentName;
      }
      userChatMessage.tags['reply-parent-msg-body'] = parent.message ?? '';
    }

    // Ensure a timestamp so merged-mode sorting works correctly.
    userChatMessage.tags['tmi-sent-ts'] ??= '${now().millisecondsSinceEpoch}';

    return userChatMessage;
  }

  /// Adds the given [emote] to the chat textfield at the cursor, in place of
  /// the word being typed when it was picked from the suggestions.
  @action
  void addEmote(Emote emote, {bool autocompleteMode = false}) {
    final text = textController.text;
    // Behind a message on its way, which is taken out once it is confirmed.
    final cursor = _isWaitingForAck ? text.length : _cursor;
    var before = text.substring(0, cursor);
    final after = text.substring(cursor);

    if (autocompleteMode && _showEmoteAutocomplete) {
      before = before.substring(0, before.length - _emoteSearch.value.length);
    } else if (before.isNotEmpty && !before.endsWith(' ')) {
      before += ' ';
    }
    before += '${emote.name} ';
    if (_isWaitingForAck) _addedWhileSending += before.substring(cursor);

    textController.value = TextEditingValue(
      text: before + (after.startsWith(' ') ? after.substring(1) : after),
      selection: TextSelection.collapsed(offset: before.length),
    );

    assetsStore.recentEmotes
      ..removeWhere(
        (recentEmote) =>
            recentEmote.name == emote.name && recentEmote.type == emote.type,
      )
      ..insert(0, emote);
  }

  /// Cancels the previous notification/timer and creates a new one with the provided [notificationMessage].
  @action
  void updateNotification(String notificationMessage) {
    // Cancel the previous notification to prevent the notification from phasing in and out
    // when copying messages repeatedly.
    _notificationTimer?.cancel();

    // Set the new notification message and create a new timer that will dismiss it after 3 seconds.
    _notification = notificationMessage;
    _notificationTimer = Timer(
      const Duration(seconds: 5),
      () => _notification = null,
    );
  }

  /// Clears the current notification immediately.
  @action
  void clearNotification() {
    _notificationTimer?.cancel();
    _notification = null;
  }

  @action
  Future<void> getRecentMessage() async {
    try {
      final recentMessages = await twitchApi
          .getRecentMessages(userLogin: channelName)
          .timeout(_historyTimeout);

      for (final message in recentMessages) {
        _handleIRCData(message);
      }
    } catch (e) {
      debugPrint('Failed to fetch recent messages: $e');
    }
  }

  /// Closes and disposes all the channels and controllers used by the store.
  void dispose() {
    _shouldDisconnect = true;

    _interactionPause.reset();

    _pendingChatCallbacks.clear();
    _pendingSevenTVCallbacks.clear();

    _messageBufferTimer?.cancel();
    _notificationTimer?.cancel();
    _sendingTimeoutTimer?.cancel();
    _retryTimer?.cancel();
    _welcomeTimer?.cancel();
    _returnPingTimer?.cancel();
    _sevenTVRetryTimer?.cancel();
    _lifecycleListener.dispose();
    _cancelChatDelayCountdown();
    if (_ownsSleepTimer) sleepTimer.dispose();

    // Cancel WebSocket subscriptions
    _channelListener?.cancel();
    _sevenTVChannelListener?.cancel();

    // Close WebSocket channels
    _channel?.sink.close(1000);
    _sevenTVChannel?.sink.close(1000);

    for (final reactionDisposer in reactions) {
      reactionDisposer();
    }

    textFieldFocusNode.dispose();
    textController.dispose();
    scrollController.dispose();

    assetsStore.dispose();
    chatDetailsStore.dispose();
  }

  /// Unfocuses the text field.
  @action
  void unfocusInput() {
    textFieldFocusNode.unfocus();
  }

  /// Requests focus for the text field.
  @action
  void safeRequestFocus() {
    textFieldFocusNode.requestFocus();
  }
}

class _DelayedCallback {
  _DelayedCallback({required this.receivedAt, required this.callback});

  final DateTime receivedAt;
  final void Function() callback;
}

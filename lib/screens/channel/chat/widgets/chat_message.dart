import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/constants.dart';
import 'package:frosty/models/irc.dart';
import 'package:frosty/models/user.dart';
import 'package:frosty/screens/channel/chat/stores/chat_store.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_user_modal.dart';
import 'package:frosty/screens/channel/chat/widgets/moderation_actions.dart';
import 'package:frosty/screens/channel/chat/widgets/reply_thread.dart';
import 'package:frosty/screens/channel/chat/widgets/source_channel_picture.dart';
import 'package:frosty/utils.dart';
import 'package:frosty/utils/context_extensions.dart';
import 'package:frosty/utils/modal_bottom_sheet.dart';
import 'package:material_ui/material_ui.dart';

class ChatMessage extends StatelessWidget {
  final IRCMessage ircMessage;
  final ChatStore chatStore;
  final bool isModal;
  final bool forceTimestamp;
  final bool showReplyHeader;
  final bool isInReplyThread;

  /// Override for merged chat view — provides combined channel profiles.
  final Map<String, UserTwitch>? overrideChannelIdToUserTwitch;

  /// Override for merged chat view — sets the active/send-target channel ID.
  final String? overrideCurrentChannelId;

  /// In merged mode, the active tab's ChatStore for notifications and emote
  /// menu. Composer actions (reply/paste) use [onActivateSourceTab] to switch
  /// to the source tab first, then operate on [chatStore] directly.
  final ChatStore? inputChatStore;

  /// In merged mode, switches the active tab to this message's source channel.
  final VoidCallback? onActivateSourceTab;

  const ChatMessage({
    super.key,
    required this.ircMessage,
    required this.chatStore,
    this.isModal = false,
    this.forceTimestamp = false,
    this.showReplyHeader = true,
    this.isInReplyThread = false,
    this.overrideChannelIdToUserTwitch,
    this.overrideCurrentChannelId,
    this.inputChatStore,
    this.onActivateSourceTab,
  });

  void onTapName(BuildContext context) {
    // Ignore if the message is a recent message in the modal bottom sheet.
    if (isModal) return;

    // Ignore if long-pressing own username.
    final username = ircMessage.user;
    final userId = ircMessage.tags['user-id'];
    if (username == null ||
        userId == null ||
        username == chatStore.auth.user.details?.login) {
      return;
    }

    showModalBottomSheetWithProperFocus(
      isScrollControlled: true,
      context: context,
      builder: (context) => ChatUserModal(
        chatStore: chatStore,
        username: username,
        userId: userId,
        displayName: ircMessage.tags['display-name'] ?? username,
        inputChatStore: inputChatStore,
        onActivateSourceTab: onActivateSourceTab,
      ),
    );
  }

  void onTapPingedUser(BuildContext context, {required String nickname}) {
    // Ignore if the message is a recent message in the modal bottom sheet.
    if (isModal) return;

    ChatUserModal.lookUp(
      context,
      login: nickname,
      chatStore: chatStore,
      inputChatStore: inputChatStore,
      onActivateSourceTab: onActivateSourceTab,
      onFailed: _effectiveInputStore.updateNotification,
    );
  }

  /// The message as it is drawn, with this chat's emotes, badges and settings.
  List<InlineSpan> _spans(
    BuildContext context, {
    TextStyle? style,
    VoidCallback? onTapName,
    VoidCallback? onTapDeletedMessage,
    bool showMessage = true,
  }) => ircMessage.generateSpan(
    context,
    style: style,
    onTapName: onTapName,
    onTapPingedUser: (nickname) => onTapPingedUser(context, nickname: nickname),
    onTapDeletedMessage: onTapDeletedMessage,
    onLinkFailed: (link) =>
        _effectiveInputStore.updateNotification('Couldn\'t open "$link"'),
    showTwitchEmotes: chatStore.settings.showTwitchEmotes,
    showMessage: showMessage,
    assetsStore: chatStore.assetsStore,
    emoteScale: chatStore.settings.emoteScale,
    badgeScale: chatStore.settings.badgeScale,
    launchExternal: chatStore.settings.launchUrlExternal,
    timestamp: chatStore.settings.timestampType,
    forceTimestamp: forceTimestamp,
    showHistoricalTimestamps: chatStore.settings.showHistoricalTimestamps,
    channelIdToUserTwitch: _channelIdToUserTwitch,
    currentChannelId: _currentChannelId,
  );

  Map<String, UserTwitch> get _channelIdToUserTwitch =>
      overrideChannelIdToUserTwitch ??
      chatStore.assetsStore.channelIdToUserTwitch;

  String get _currentChannelId =>
      overrideCurrentChannelId ?? chatStore.channelId;

  /// The picture that [_spans] starts with, for a line that isn't one of those.
  List<InlineSpan> _sourcePicture(String? channelId) {
    final channel = _channelIdToUserTwitch[channelId];
    return [
      if (channel != null) ...[
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: SourceChannelPicture(
            channel: channel,
            isCurrent: channelId == _currentChannelId,
            size: defaultBadgeSize * chatStore.settings.badgeScale,
          ),
        ),
        const TextSpan(text: ' '),
      ],
    ];
  }

  /// The store to use for notifications and emote menu in merged mode.
  ChatStore get _effectiveInputStore => inputChatStore ?? chatStore;

  Future<void> copyMessage() async {
    // A sub alert may come without a message, but it always says what it is.
    final text = ircMessage.message ?? ircMessage.tags['system-msg'];
    if (text == null) return;

    await Clipboard.setData(ClipboardData(text: text));

    _effectiveInputStore.updateNotification('Message copied');
  }

  void onLongPressMessage(BuildContext context, TextStyle defaultTextStyle) {
    HapticFeedback.lightImpact();

    // Allow the full menu for live messages and for ones marked deleted/cleared
    // by a moderation action — those keep their tags (user-id, id), so a
    // moderator can still act on them (e.g. remove a timeout). Everything else
    // (notices, system messages) just copies.
    if (ircMessage.command != Command.privateMessage &&
        ircMessage.command != Command.userState &&
        ircMessage.command != Command.clearChat &&
        ircMessage.command != Command.clearMessage) {
      copyMessage();
      return;
    }

    showModalBottomSheetWithProperFocus(
      context: context,
      isScrollControlled: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        primary: false,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text.rich(
              TextSpan(children: _spans(context), style: defaultTextStyle),
            ),
          ),
          const Divider(indent: 12, endIndent: 12),
          ListTile(
            onTap: () {
              copyMessage();
              Navigator.pop(context);
            },
            leading: const Icon(Icons.copy),
            title: const Text('Copy message'),
          ),
          if (chatStore.auth.isLoggedIn) ...[
            ListTile(
              onTap: () async {
                await copyMessage();

                // In merged mode, switch to the source tab so the paste
                // targets the correct channel's composer.
                onActivateSourceTab?.call();

                // Paste the copied message into the text controller
                chatStore.replaceInput(ircMessage.message ?? '');
                chatStore.safeRequestFocus();
                if (context.mounted) {
                  Navigator.pop(context);
                }
              },
              leading: const Icon(Icons.content_paste),
              title: const Text('Copy message to text box'),
            ),
            ListTile(
              onTap: () {
                // In merged mode, switch to the source tab so the reply
                // targets the correct channel (reply-parent-msg-id is
                // channel-scoped).
                onActivateSourceTab?.call();

                chatStore.replyingToMessage = ircMessage;
                chatStore.safeRequestFocus();
                Navigator.pop(context);
              },
              leading: const Icon(Icons.reply),
              title: const Text('Reply to message'),
            ),
          ],
          if (ircMessage.tags['user-id'] != null)
            ModerationActions(
              chatStore: chatStore,
              inputChatStore: inputChatStore,
              targetUserId: ircMessage.tags['user-id']!,
              targetName:
                  ircMessage.tags['display-name'] ?? ircMessage.user ?? '',
              messageId: ircMessage.tags['id'],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final defaultTextStyle = DefaultTextStyle.of(context).style;
    final messageHeaderTextColor = defaultTextStyle.color?.withValues(
      alpha: 0.5,
    );
    const messageHeaderFontWeight = FontWeight.w600;

    // The list hands over every message again whenever one is added.
    return _KeptWhileSame(
      values: (
        ircMessage,
        // A moderator can change these after the message was drawn.
        ircMessage.command,
        ircMessage.tags['ban-duration'],
        chatStore,
        isModal,
        forceTimestamp,
        showReplyHeader,
        isInReplyThread,
        overrideChannelIdToUserTwitch,
        overrideCurrentChannelId,
        inputChatStore,
        defaultTextStyle,
      ),
      builder: (context) {
        final messageHeaderIconSize =
            defaultBadgeSize * chatStore.settings.badgeScale;
        Color? highlightColor;
        final Widget renderMessage;

        switch (ircMessage.command) {
          case Command.privateMessage:
          case Command.userState:
            final shouldHighlightFirstMessage =
                chatStore.settings.highlightFirstTimeChatter &&
                ircMessage.tags['first-msg'] == '1';
            final shouldHighlightMessage =
                chatStore.settings.showUserNotices &&
                ircMessage.tags['msg-id'] == 'highlighted-message';

            final messageSpan = Text.rich(
              TextSpan(
                children: _spans(
                  context,
                  style: defaultTextStyle,
                  onTapName: () => onTapName(context),
                ),
              ),
            );

            // Check if the message is replying to another message.
            final replyUser = ircMessage.tags['reply-parent-display-name'];
            final replyBody = ircMessage.tags['reply-parent-msg-body'];

            Widget? messageHeaderIcon;
            Widget? messageHeader;
            if (replyUser != null && replyBody != null && showReplyHeader) {
              messageHeaderIcon = Icon(
                Icons.chat_rounded,
                size: messageHeaderIconSize,
                color: messageHeaderTextColor,
              );
              messageHeader = GestureDetector(
                onTap: isModal
                    ? null
                    : () => showModalBottomSheetWithProperFocus(
                        context: context,
                        builder: (context) {
                          return ReplyThread(
                            selectedMessage: ircMessage,
                            chatStore: chatStore,
                            inputChatStore: inputChatStore,
                            onActivateSourceTab: onActivateSourceTab,
                          );
                        },
                      ),
                child: Text.rich(
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  TextSpan(
                    children: [
                      TextSpan(
                        text: replyUser,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: messageHeaderTextColor,
                        ),
                      ),
                      TextSpan(
                        text: ': $replyBody',
                        style: TextStyle(color: messageHeaderTextColor),
                      ),
                    ],
                  ),
                ),
              );
            } else if (shouldHighlightFirstMessage) {
              highlightColor = context.frostyColors.highlightedMessage;
              messageHeaderIcon = Icon(
                Icons.auto_awesome_rounded,
                size: messageHeaderIconSize,
                color: messageHeaderTextColor,
              );
              messageHeader = Text(
                'First message',
                style: TextStyle(
                  fontWeight: messageHeaderFontWeight,
                  color: messageHeaderTextColor,
                ),
              );
            } else if (shouldHighlightMessage) {
              highlightColor = context.frostyColors.highlightedMessage;
              messageHeader = Text(
                'Highlighted message',
                style: TextStyle(
                  fontWeight: messageHeaderFontWeight,
                  color: messageHeaderTextColor,
                ),
              );
            }

            if (chatStore.settings.highlightedChatters.contains(
              ircMessage.tags['user-id'],
            )) {
              highlightColor = context.colorScheme.primary;
            }

            // If user is being mentioned in the message, highlight it red.
            if (ircMessage.mention == true) {
              highlightColor = context.colorScheme.error;
            }

            if (messageHeader != null) {
              renderMessage = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  if (messageHeaderIcon != null)
                    Row(
                      spacing: 4,
                      children: [
                        messageHeaderIcon,
                        Flexible(child: messageHeader),
                      ],
                    )
                  else
                    messageHeader,
                  messageSpan,
                ],
              );
            } else {
              renderMessage = messageSpan;
            }

            break;
          case Command.clearChat:
          case Command.clearMessage:
            // Render timeouts and bans
            final banDuration = ircMessage.tags['ban-duration'];

            renderMessage = Opacity(
              opacity: 0.5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  if (banDuration == null)
                    if (ircMessage.command == Command.clearMessage)
                      const Text(
                        'Message deleted',
                        style: TextStyle(fontWeight: messageHeaderFontWeight),
                      )
                    else
                      const Text(
                        'Permanently banned',
                        style: TextStyle(fontWeight: messageHeaderFontWeight),
                      )
                  else
                    Text(
                      'Timed out for ${describeSeconds(int.parse(banDuration))}',
                      style: const TextStyle(
                        fontWeight: messageHeaderFontWeight,
                      ),
                    ),
                  Text.rich(
                    TextSpan(
                      children: _spans(
                        context,
                        style: defaultTextStyle,
                        onTapName: () => onTapName(context),
                        showMessage:
                            chatStore.settings.showDeletedMessages ||
                            chatStore.revealedMessageIds.contains(
                              ircMessage.tags['id'],
                            ),
                        onTapDeletedMessage: () {
                          if (ircMessage.tags['id'] != null) {
                            chatStore.revealMessage(ircMessage.tags['id']!);
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
            );
            break;
          case Command.notice:
            // Use tabular figures so countdown numbers don't shift horizontally
            final noticeStyle = TextStyle(
              color: messageHeaderTextColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            );
            final hasAction =
                ircMessage.actionCallback != null &&
                ircMessage.actionLabel != null;
            renderMessage = Text.rich(
              TextSpan(
                children: [
                  // Twitch doesn't tell the room, but each chat only gets its own.
                  if (overrideChannelIdToUserTwitch != null)
                    ..._sourcePicture(chatStore.channelId),
                  TextSpan(text: ircMessage.message ?? '', style: noticeStyle),
                  if (hasAction) ...[
                    TextSpan(text: ' '),
                    TextSpan(
                      text: ircMessage.actionLabel!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.underline,
                        decorationColor: Theme.of(context).colorScheme.primary,
                      ),
                      recognizer: TapGestureRecognizer()
                        ..onTap = ircMessage.actionCallback,
                    ),
                  ],
                ],
              ),
            );
            break;
          case Command.userNotice:
            if (chatStore.settings.showUserNotices) {
              highlightColor = context.frostyColors.highlightedMessage;
              Widget? messageHeaderIcon;
              Widget? messageHeader;

              if (ircMessage.tags.containsKey('system-msg')) {
                final messageId = ircMessage.tags['msg-id'];
                final isGift = messageId?.contains('gift') == true;
                final isSub = messageId?.contains('sub') == true;
                final isRaid = messageId?.contains('raid') == true;
                final isPrime =
                    ircMessage.tags['msg-param-sub-plan'] == 'Prime';

                IconData? icon;
                if (isGift) {
                  icon = Icons.card_giftcard_rounded;
                } else if (isPrime) {
                  icon = Icons.workspace_premium_rounded;
                } else if (isSub) {
                  icon = Icons.star_rounded;
                } else if (isRaid) {
                  icon = Icons.people_rounded;
                }

                if (icon != null) {
                  messageHeaderIcon = Icon(
                    icon,
                    size: messageHeaderIconSize,
                    color: messageHeaderTextColor,
                  );
                }

                messageHeader = Text.rich(
                  TextSpan(
                    children: [
                      // A message below it starts with the picture.
                      if (ircMessage.message == null)
                        ..._sourcePicture(ircMessage.sourceChannelId),
                      TextSpan(text: ircMessage.tags['system-msg']),
                    ],
                  ),
                  style: TextStyle(
                    fontWeight: messageHeaderFontWeight,
                    color: messageHeaderTextColor,
                  ),
                );
              } else if (ircMessage.tags['msg-id'] == 'announcement') {
                messageHeaderIcon = Icon(
                  Icons.campaign_rounded,
                  size: messageHeaderIconSize,
                  color: messageHeaderTextColor,
                );
                messageHeader = Text(
                  'Announcement',
                  style: TextStyle(
                    fontWeight: messageHeaderFontWeight,
                    color: messageHeaderTextColor,
                  ),
                );
              }

              renderMessage = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  if (messageHeader != null)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        if (messageHeaderIcon != null) ...[messageHeaderIcon],
                        Expanded(child: messageHeader),
                      ],
                    ),
                  if (ircMessage.message != null) ...[
                    Text.rich(
                      TextSpan(
                        children: _spans(
                          context,
                          style: defaultTextStyle,
                          onTapName: () => onTapName(context),
                        ),
                      ),
                    ),
                  ],
                ],
              );
            } else {
              renderMessage = const SizedBox();
            }
            break;
          default:
            renderMessage = const SizedBox();
        }

        // Check if this is a reply message in reply thread context for indentation
        final isReplyInThread =
            isInReplyThread &&
            ircMessage.tags['reply-parent-display-name'] != null &&
            ircMessage.tags['reply-parent-msg-body'] != null;

        // Add reply icon for messages in reply thread
        final messageWithIcon = isReplyInThread
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8.0, top: 2.0),
                    child: Icon(
                      Icons.subdirectory_arrow_right_rounded,
                      size: 16,
                      color: messageHeaderTextColor,
                    ),
                  ),
                  Expanded(child: renderMessage),
                ],
              )
            : renderMessage;

        final paddedMessage = Padding(
          padding: EdgeInsets.only(
            top: chatStore.settings.messageSpacing / 2,
            bottom: chatStore.settings.messageSpacing / 2,
            left: isReplyInThread ? 16 : (highlightColor == null ? 12 : 0),
            right: highlightColor == null ? 12 : 0,
          ),
          child: messageWithIcon,
        );

        // Add a divider above the message if dividers are enabled.
        final dividedMessage = chatStore.settings.showChatMessageDividers
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [paddedMessage, const Divider()],
              )
            : paddedMessage;

        // Color the message if the color has been set.
        final coloredMessage = highlightColor == null
            ? dividedMessage
            : Container(
                padding: const EdgeInsets.only(left: 8, right: 12),
                decoration: BoxDecoration(
                  color: highlightColor.withValues(alpha: 0.1),
                  border: Border(
                    left: BorderSide(color: highlightColor, width: 4),
                  ),
                ),
                child: dividedMessage,
              );

        final shouldFade = chatStore.shouldFadeMessage(
          sourceChannelId: ircMessage.sourceChannelId,
          overrideCurrentChannelId: overrideCurrentChannelId,
        );

        final fadedMessage = shouldFade
            ? Opacity(opacity: 0.55, child: coloredMessage)
            : coloredMessage;

        final finalMessage = InkWell(
          onTap: () {
            FocusScope.of(context).unfocus();
            if (_effectiveInputStore.assetsStore.showEmoteMenu) {
              _effectiveInputStore.assetsStore.showEmoteMenu = false;
            }
          },
          onLongPress: () => onLongPressMessage(context, defaultTextStyle),
          child: fadedMessage,
        );

        return finalMessage;
      },
    );
  }
}

/// Watches what [builder] reads, like [Observer], and otherwise only builds
/// again once one of the [values] is another one.
class _KeptWhileSame extends StatefulWidget {
  final Record values;
  final WidgetBuilder builder;

  const _KeptWhileSame({required this.values, required this.builder});

  @override
  State<_KeptWhileSame> createState() => _KeptWhileSameState();
}

class _KeptWhileSameState extends State<_KeptWhileSame> {
  late var _values = widget.values;
  late var _child = Observer(builder: widget.builder);

  @override
  Widget build(BuildContext context) {
    if (widget.values != _values) {
      _values = widget.values;
      _child = Observer(builder: widget.builder);
    }
    return _child;
  }
}

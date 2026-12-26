import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/models/user.dart';
import 'package:frosty/screens/channel/chat/stores/chat_store.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_message.dart';
import 'package:frosty/screens/channel/chat/widgets/moderation_actions.dart';
import 'package:frosty/utils.dart';
import 'package:frosty/utils/modal_bottom_sheet.dart';
import 'package:frosty/widgets/alert_message.dart';
import 'package:frosty/widgets/frosty_scrollbar.dart';
import 'package:frosty/widgets/profile_picture.dart';
import 'package:frosty/widgets/user_actions_modal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class ChatUserModal extends StatefulWidget {
  final ChatStore chatStore;
  final String username;
  final String displayName;
  final String userId;

  /// See [ChatMessage.inputChatStore].
  final ChatStore? inputChatStore;
  final VoidCallback? onActivateSourceTab;

  const ChatUserModal({
    super.key,
    required this.chatStore,
    required this.username,
    required this.displayName,
    required this.userId,
    this.inputChatStore,
    this.onActivateSourceTab,
  });

  /// Looks up the person called [login] and opens the sheet about them, or
  /// tells [onFailed] why it can't.
  static Future<void> lookUp(
    BuildContext context, {
    required String login,
    required ChatStore chatStore,
    required void Function(String reason) onFailed,
    ChatStore? inputChatStore,
    VoidCallback? onActivateSourceTab,
  }) async {
    final UserTwitch user;
    try {
      user = await context.read<TwitchApi>().getUser(userLogin: login);
    } on LoginEndedException {
      // The dialog says so.
      return;
    } on ApiException catch (e) {
      if (!context.mounted) return;
      onFailed(
        e is NotFoundException
            ? 'There\'s no one named "$login"'
            : 'Couldn\'t look up "$login"',
      );
      return;
    }
    if (!context.mounted) return;

    showModalBottomSheetWithProperFocus(
      isScrollControlled: true,
      context: context,
      builder: (context) => ChatUserModal(
        chatStore: chatStore,
        username: user.login,
        userId: user.id,
        displayName: user.displayName,
        inputChatStore: inputChatStore,
        onActivateSourceTab: onActivateSourceTab,
      ),
    );
  }

  @override
  State<ChatUserModal> createState() => _ChatUserModalState();
}

class _ChatUserModalState extends State<ChatUserModal> {
  @override
  Widget build(BuildContext context) {
    final name = getReadableName(widget.displayName, widget.username);

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.5,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            contentPadding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
            leading: ProfilePicture(userLogin: widget.username),
            title: Row(
              children: [
                Flexible(
                  child: Tooltip(
                    message: name,
                    child: Text(
                      name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.chatStore.auth.isLoggedIn)
                  IconButton(
                    tooltip: 'Reply',
                    onPressed: () {
                      widget.onActivateSourceTab?.call();
                      widget.chatStore.replaceInput('@${widget.username} ');
                      Navigator.pop(context);
                      widget.chatStore.safeRequestFocus();
                    },
                    icon: const Icon(Icons.reply_rounded),
                  ),
                IconButton(
                  tooltip: 'More',
                  onPressed: () => showModalBottomSheetWithProperFocus(
                    context: context,
                    builder: (context) => UserActionsModal(
                      authStore: widget.chatStore.auth,
                      name: name,
                      userLogin: widget.username,
                      userId: widget.userId,
                      isHighlighted: widget
                          .chatStore
                          .settings
                          .highlightedChatters
                          .contains(widget.userId),
                      onHighlightToggle: () => widget.chatStore.settings
                          .toggleHighlightedChatter(widget.userId),
                      // Moderator actions for this user (no messageId → no
                      // Delete); renders nothing for non-moderators.
                      moderationActions: ModerationActions(
                        chatStore: widget.chatStore,
                        inputChatStore: widget.inputChatStore,
                        targetUserId: widget.userId,
                        targetName: name,
                      ),
                    ),
                  ),
                  icon: Icon(Icons.adaptive.more_rounded),
                ),
              ],
            ),
          ),
          const Divider(indent: 12, endIndent: 12),
          Expanded(
            child: Observer(
              builder: (context) {
                final userMessages = widget.chatStore.messages.reversed
                    .where((message) => message.user == widget.username)
                    .toList();

                if (userMessages.isEmpty) {
                  return const AlertMessage(message: 'No recent messages');
                }

                return MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(
                      widget.chatStore.settings.messageScale,
                    ),
                  ),
                  child: DefaultTextStyle(
                    style: DefaultTextStyle.of(context).style.copyWith(
                      fontSize: widget.chatStore.settings.fontSize,
                    ),
                    child: FrostyScrollbar(
                      child: ListView.builder(
                        reverse: true,
                        primary: false,
                        itemCount: userMessages.length,
                        itemBuilder: (context, index) => ChatMessage(
                          ircMessage: userMessages[index],
                          chatStore: widget.chatStore,
                          inputChatStore: widget.inputChatStore,
                          onActivateSourceTab: widget.onActivateSourceTab,
                          isModal: true,
                          forceTimestamp: true,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

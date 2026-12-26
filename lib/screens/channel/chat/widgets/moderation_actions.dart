import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/screens/channel/chat/stores/chat_store.dart';
import 'package:frosty/screens/onboarding/login_webview.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:frosty/utils/twitch_oauth_scopes.dart';
import 'package:material_ui/material_ui.dart';

/// Moderator actions (delete / timeout / ban, plus unban) for [targetUserId],
/// reused by the message long-press menu and the user panel.
///
/// Renders nothing unless the viewer can moderate the channel, or should see
/// an opt-in row when IRC/broadcaster hints mod capability without OAuth scopes.
/// [messageId] enables the per-message Delete action; omit it (e.g. the user
/// panel, which isn't tied to one message) to hide Delete. The unban action
/// only appears when the user is currently banned/timed-out (seen via CLEARCHAT).
class ModerationActions extends StatelessWidget {
  final ChatStore chatStore;
  final String targetUserId;

  /// Display name used in confirmation notifications.
  final String targetName;

  /// The message to delete; null hides the Delete action.
  final String? messageId;

  /// The chat that is open, which says how it went. Another than [chatStore]
  /// for a merged message.
  final ChatStore? inputChatStore;

  const ModerationActions({
    super.key,
    required this.chatStore,
    required this.targetUserId,
    required this.targetName,
    this.messageId,
    this.inputChatStore,
  });

  @override
  Widget build(BuildContext context) {
    return Observer(
      builder: (context) {
        final auth = chatStore.auth;
        final hasModScopes = auth.hasModeratorScopes;

        if (hasModScopes) {
          if (auth.user.canPerformModeratorActions(chatStore.channelId)) {
            return _actionsColumn(context);
          }
          return const SizedBox.shrink();
        }

        // IRC/broadcaster is a CTA hint only — not authority to call Helix.
        // Read userState.mod only on the no-scopes path so USERSTATE acks do
        // not rebuild this sheet while real actions are already available.
        final isBroadcaster = auth.user.details?.id == chatStore.channelId;
        final ircModHint = chatStore.userState.mod;
        if (isBroadcaster || ircModHint) {
          return _enableModeratorToolsRow(context, auth);
        }

        return const SizedBox.shrink();
      },
    );
  }

  Widget _enableModeratorToolsRow(BuildContext context, AuthStore auth) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Divider(),
        ListTile(
          onTap: () {
            Navigator.pop(context);
            // Use the root navigator after closing the sheet.
            openAllowFeature(auth, TwitchFeature.moderatorTools);
          },
          leading: const Icon(Icons.shield_outlined),
          title: const Text('Turn on moderator tools'),
          subtitle: const Text(
            'Twitch asks if Frosty may delete messages, and time out and ban users.',
          ),
        ),
      ],
    );
  }

  Widget _actionsColumn(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Divider(),
        // Compact one-row punitive actions, ordered least- to most-destructive.
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Row(
            children: [
              if (messageId != null) ...[
                Expanded(
                  child: _button(
                    Icons.delete_outline,
                    'Delete',
                    () => _run(
                      context,
                      _delete,
                      done: 'Message deleted',
                      failed: "Couldn't delete $targetName's message",
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: _button(
                  Icons.timer_outlined,
                  'Time out 10 min',
                  () => _run(
                    context,
                    _timeout,
                    done: '$targetName timed out for 10 minutes',
                    failed: "Couldn't time out $targetName",
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _button(
                  Icons.block,
                  'Ban',
                  () => _run(
                    context,
                    _ban,
                    done: '$targetName banned',
                    failed: "Couldn't ban $targetName",
                  ),
                ),
              ),
            ],
          ),
        ),
        // Recovery action, separate from the punitive row to avoid mistaps and
        // only shown when the user is actually banned/timed-out.
        if (chatStore.isUserBannedOrTimedOut(targetUserId))
          ListTile(
            onTap: () => _run(
              context,
              _unban,
              done: "Removed $targetName's ban or timeout",
              failed: "Couldn't remove $targetName's ban or timeout",
            ),
            leading: const Icon(Icons.lock_open_rounded),
            title: const Text('Remove ban or timeout'),
          ),
      ],
    );
  }

  /// Compact icon-over-label button.
  Widget _button(IconData icon, String label, VoidCallback onTap) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 10),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, style: const TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  /// Closes the sheet, runs [action], and says [done], or [failed] and why.
  Future<void> _run(
    BuildContext context,
    Future<bool> Function() action, {
    required String done,
    required String failed,
  }) async {
    Navigator.pop(context);
    try {
      _notify(await action() ? done : failed);
    } on LoginEndedException {
      // The dialog says so.
    } on ApiException catch (e) {
      _notify('$failed. ${e.message}');
    }
  }

  void _notify(String message) =>
      (inputChatStore ?? chatStore).updateNotification(message);

  Future<bool> _delete() => chatStore.auth.user.deleteMessage(
    broadcasterId: chatStore.channelId,
    messageId: messageId!,
  );

  Future<bool> _timeout() => chatStore.auth.user.banOrTimeoutUser(
    broadcasterId: chatStore.channelId,
    userIdToBan: targetUserId,
    duration: 600, // 10 minutes
  );

  Future<bool> _ban() => chatStore.auth.user.banOrTimeoutUser(
    broadcasterId: chatStore.channelId,
    userIdToBan: targetUserId,
  );

  Future<bool> _unban() async {
    final success = await chatStore.auth.user.unbanUser(
      broadcasterId: chatStore.channelId,
      userIdToUnban: targetUserId,
    );
    if (success) chatStore.clearUserBanState(targetUserId);
    return success;
  }
}

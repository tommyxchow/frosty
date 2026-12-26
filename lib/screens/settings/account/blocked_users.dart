import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/apis/base_api_client.dart'
    show ApiException, LoginEndedException;
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:frosty/utils.dart';
import 'package:frosty/widgets/alert_message.dart';
import 'package:frosty/widgets/settings_page_layout.dart';
import 'package:material_ui/material_ui.dart';

class BlockedUsers extends StatelessWidget {
  final AuthStore authStore;

  const BlockedUsers({super.key, required this.authStore});

  Future<void> _refresh(BuildContext context) async {
    HapticFeedback.lightImpact();
    try {
      await authStore.user.refreshBlockedUsers();
    } on LoginEndedException {
      // The dialog says so.
    } on ApiException catch (e) {
      debugPrint('Refreshing the block list failed: $e');
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: AlertMessage(
            message: "Couldn't load your blocked users",
            centered: false,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Observer(
      builder: (context) {
        if (authStore.user.blockedUsers.isEmpty) {
          return RefreshIndicator.adaptive(
            onRefresh: () => _refresh(context),
            child: const CustomScrollView(
              // It has to move to be pulled down.
              physics: AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: AlertMessage(
                      message: 'No blocked users',
                      vertical: true,
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        return SettingsPageLayout(
          onRefresh: () => _refresh(context),
          children: authStore.user.blockedUsers.map((blockedUser) {
            final displayName = getReadableName(
              blockedUser.displayName,
              blockedUser.userLogin,
            );

            return ListTile(
              title: Text(displayName),
              trailing: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: () => authStore.showBlockDialog(
                  context,
                  targetUser: displayName,
                  targetUserId: blockedUser.userId,
                ),
                child: const Text('Unblock'),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}

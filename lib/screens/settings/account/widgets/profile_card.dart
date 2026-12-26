import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/screens/onboarding/login_webview.dart';
import 'package:frosty/screens/settings/account/account_options.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:frosty/utils/modal_bottom_sheet.dart';
import 'package:frosty/widgets/frosty_dialog.dart';
import 'package:frosty/widgets/profile_picture.dart';
import 'package:material_ui/material_ui.dart';

class ProfileCard extends StatelessWidget {
  final AuthStore authStore;

  const ProfileCard({super.key, required this.authStore});

  Future<void> _showAccountOptionsModalBottomSheet(BuildContext context) {
    return showModalBottomSheetWithProperFocus(
      context: context,
      builder: (context) {
        return AccountOptions(authStore: authStore);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Observer(
      builder: (context) {
        if (authStore.error != null) {
          return ListTile(
            leading: Icon(
              Icons.error_outline_rounded,
              color: Theme.of(context).colorScheme.error,
            ),
            title: const Text("Couldn't get an answer from Twitch"),
            trailing: FilledButton.tonal(
              onPressed: authStore.init,
              child: const Text('Try again'),
            ),
          );
        }
        if (authStore.isLoggedIn && authStore.user.details != null) {
          final hasToken = authStore.gqlToken != null;
          return ListTile(
            leading: ProfilePicture(
              userLogin: authStore.user.details!.login,
              radius: 12,
            ),
            title: Text.rich(
              TextSpan(
                text: authStore.user.details!.displayName,
                children: [
                  const WidgetSpan(child: SizedBox(width: 6)),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        final navigator = Navigator.of(context);
                        showDialog(
                          context: context,
                          builder: (dialogContext) => FrostyDialog(
                            title: 'Ads and subscriptions',
                            message: hasToken
                                ? "Frosty's player is logged in to Twitch too, so your subscriptions and Turbo keep ads away like they do on Twitch."
                                : "Frosty's player isn't logged in to Twitch, so you may see ads even with a subscription or Turbo. Log in again to fix that.",
                            actions: hasToken
                                ? [
                                    TextButton(
                                      onPressed: Navigator.of(
                                        dialogContext,
                                      ).pop,
                                      child: const Text('Close'),
                                    ),
                                  ]
                                : [
                                    TextButton(
                                      onPressed: Navigator.of(
                                        dialogContext,
                                      ).pop,
                                      child: const Text('Cancel'),
                                    ),
                                    FilledButton(
                                      onPressed: () {
                                        Navigator.of(dialogContext).pop();
                                        navigator.push(
                                          MaterialPageRoute(
                                            builder: (context) =>
                                                LoginWebView(),
                                          ),
                                        );
                                      },
                                      child: const Text('Log in'),
                                    ),
                                  ],
                          ),
                        );
                      },
                      // Padding enlarges the hit target without stealing taps
                      // on the display name / surrounding ListTile.
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          hasToken
                              ? Icons.check_circle_outline_rounded
                              : Icons.info_outline_rounded,
                          size: 16,
                          color: hasToken ? Colors.green : Colors.amber,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _showAccountOptionsModalBottomSheet(context),
          );
        }
        return ListTile(
          leading: const Icon(Icons.no_accounts_rounded),
          title: const Text('Not logged in'),
          subtitle: const Text(
            'Log in to chat and see the channels you follow.',
          ),
          trailing: const SizedBox(
            height: double.infinity,
            child: Icon(Icons.chevron_right_rounded),
          ),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (context) => LoginWebView()),
          ),
          onLongPress: () async {
            final clipboardText = (await Clipboard.getData(
              Clipboard.kTextPlain,
            ))?.text;

            if (clipboardText == null) return;

            authStore.login(token: clipboardText, isPasted: true);
          },
        );
      },
    );
  }
}

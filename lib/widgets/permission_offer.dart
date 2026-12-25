import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/screens/onboarding/login_webview.dart';
import 'package:frosty/utils/context_extensions.dart';
import 'package:frosty/utils/twitch_oauth_scopes.dart';
import 'package:material_ui/material_ui.dart';

/// One line for someone whose sign-in is from before the app asked for what
/// [feature] needs. It goes where they would look for it, and takes no room for
/// anyone else, or once they closed it.
class PermissionOffer extends StatelessWidget {
  const PermissionOffer({
    super.key,
    required this.feature,
    required this.message,
  });

  final TwitchFeature feature;
  final String message;

  @override
  Widget build(BuildContext context) {
    final auth = context.authStore;
    return Observer(
      builder: (context) {
        if (!auth.shouldOffer(feature)) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 0, 4),
          child: Row(
            children: [
              Expanded(
                // In a narrow chat the button goes under the text.
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      message,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    TextButton(
                      onPressed: () => openAllowFeature(auth, feature),
                      child: const Text('Log in'),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => auth.closeOffer(feature),
                icon: const Icon(Icons.close_rounded),
                tooltip: "Don't show this again",
                iconSize: 20,
              ),
            ],
          ),
        );
      },
    );
  }
}

import 'package:frosty/main.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:frosty/widgets/frosty_app_bar.dart';
import 'package:frosty/widgets/frosty_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Pushes the atomic moderator-scopes upgrade WebView. Ends when it is closed.
Future<void> openEnableModeratorTools(
  AuthStore authStore, {
  BuildContext? context,
}) async {
  final navContext = context ?? navigatorKey.currentContext;
  if (navContext == null) return;
  await Navigator.of(navContext).push(
    MaterialPageRoute<void>(
      builder: (context) => Provider<AuthStore>.value(
        value: authStore,
        child: const LoginWebView(upgradeModeratorScopes: true),
      ),
    ),
  );
}

/// Reusable WebView widget for Twitch OAuth login flow
class LoginWebView extends StatefulWidget {
  /// Optional widget to navigate to after successful login
  final Widget? routeAfter;

  /// When true, requests core + moderator scopes and runs the atomic upgrade
  /// commit instead of a full [AuthStore.login].
  final bool upgradeModeratorScopes;

  const LoginWebView({
    super.key,
    this.routeAfter,
    this.upgradeModeratorScopes = false,
  });

  @override
  State<LoginWebView> createState() => _LoginWebViewState();
}

class _LoginWebViewState extends State<LoginWebView> {
  // Made once, since a new one starts the login over.
  late final _controller = context
      .read<AuthStore>()
      .createAuthWebViewController(
        findLoginPage: () => mounted ? ModalRoute.of(context) : null,
        routeAfter: widget.routeAfter,
        upgradeModeratorScopes: widget.upgradeModeratorScopes,
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: FrostyAppBar(
        title: Text(
          widget.upgradeModeratorScopes
              ? 'Enable moderator tools'
              : 'Connect with Twitch',
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.help_rounded),
            onPressed: () => showDialog(
              context: context,
              builder: (context) {
                return FrostyDialog(
                  title: 'Workaround for the Twitch cookie banner',
                  message:
                      'If the Twitch cookie banner is still blocking the login, try clicking one of the links in the cookie policy description and navigating until you reach the Twitch home page. From there, try logging in from the top-right profile icon. Once logged in, go back to the first onboarding step and try again.',
                  actions: [
                    TextButton(
                      onPressed: Navigator.of(context).pop,
                      child: const Text('Close'),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      body: WebViewWidget(controller: _controller),
    );
  }
}

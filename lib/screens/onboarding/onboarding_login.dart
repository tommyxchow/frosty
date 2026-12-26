import 'package:frosty/screens/onboarding/login_webview.dart';
import 'package:frosty/screens/onboarding/onboarding_scaffold.dart';
import 'package:frosty/screens/onboarding/onboarding_setup.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_icons/simple_icons.dart';

class OnboardingLogin extends StatelessWidget {
  const OnboardingLogin({super.key});

  @override
  Widget build(BuildContext context) {
    return OnboardingScaffold(
      header: 'Log in',
      subtitle: 'Log in to chat and see the channels you follow.',
      disclaimer:
          'You log in on Twitch\'s own page. It shows what Frosty may do before you agree.',
      buttonText: 'Log in with Twitch',
      buttonIcon: const Icon(SimpleIcons.twitch),
      skipRoute: const OnboardingSetup(),
      route: LoginWebView(routeAfter: const OnboardingSetup()),
    );
  }
}

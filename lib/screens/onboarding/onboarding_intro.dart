import 'package:frosty/screens/onboarding/onboarding_login.dart';
import 'package:frosty/screens/onboarding/onboarding_scaffold.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

class OnboardingIntro extends StatelessWidget {
  const OnboardingIntro({super.key});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PackageInfo>(
      future: PackageInfo.fromPlatform(),
      builder: (context, snapshot) {
        return OnboardingScaffold(
          header: 'Frosty',
          subtitle:
              'Watch Twitch on your phone, with 7TV, BetterTTV (BTTV), and FrankerFaceZ (FFZ) emotes in chat.',
          showLogo: true,
          disclaimer: snapshot.hasData
              ? 'v${snapshot.data?.version} (${snapshot.data?.buildNumber})'
              : null,
          route: const OnboardingLogin(),
        );
      },
    );
  }
}

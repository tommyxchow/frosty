import 'package:collection/collection.dart';
import 'package:frosty/screens/home/home.dart';
import 'package:frosty/screens/onboarding/onboarding_scaffold.dart';
import 'package:material_ui/material_ui.dart';

class OnboardingWelcome extends StatelessWidget {
  const OnboardingWelcome({super.key});

  @override
  Widget build(BuildContext context) {
    const text = [
      'To report a bug, ask for a feature, or see how Frosty is made, tap the GitHub icon at the top right of the settings page.',
      'To see what changed in each version, tap "Release notes" in settings.',
      'If you like Frosty, leave a rating or a review in the app store.',
    ];

    return OnboardingScaffold(
      header: 'Welcome',
      subtitle: 'A few things before you start',
      content: Opacity(
        opacity: 0.8,
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: text
              .mapIndexed(
                (index, sentence) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: ListTile(
                    leading: Text(
                      '${index + 1}.',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    title: Text(sentence),
                  ),
                ),
              )
              .toList(),
        ),
      ),
      buttonText: 'Start watching',
      isLast: true,
      route: const Home(),
    );
  }
}

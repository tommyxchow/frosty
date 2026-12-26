import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/gestures.dart';
// import removed: flutter_colorpicker
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/screens/onboarding/onboarding_scaffold.dart';
import 'package:frosty/screens/onboarding/onboarding_welcome.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:frosty/screens/settings/widgets/settings_list_switch.dart';
import 'package:frosty/utils/context_extensions.dart';
import 'package:frosty/widgets/accent_color_setting.dart';
import 'package:frosty/widgets/theme_selection_setting.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

class OnboardingSetup extends StatelessWidget {
  const OnboardingSetup({super.key});

  @override
  Widget build(BuildContext context) {
    final settingsStore = context.read<SettingsStore>();

    return OnboardingScaffold(
      header: 'Setup',
      subtitle:
          'Let\'s tweak some settings before you get started. You can always change these and more later.',
      content: Observer(
        builder: (context) {
          return ListView(
            children: [
              ThemeSelectionSetting(settingsStore: settingsStore),
              AccentColorSetting(settingsStore: settingsStore),
              SettingsListSwitch(
                title: 'Load recent messages',
                subtitle: Text.rich(
                  TextSpan(
                    text:
                        'Shows messages from before you opened a chat, using a service outside Twitch: ',
                    children: [
                      TextSpan(
                        text: 'https://recent-messages.robotty.de/',
                        style: TextStyle(
                          color: context.colorScheme.primary,
                          decoration: TextDecoration.underline,
                          decorationColor: context.colorScheme.primary,
                        ),
                        recognizer: TapGestureRecognizer()
                          ..onTap = () => launchUrl(
                            Uri.parse('https://recent-messages.robotty.de/'),
                            mode: settingsStore.launchUrlExternal
                                ? LaunchMode.externalApplication
                                : LaunchMode.inAppBrowserView,
                          ),
                      ),
                    ],
                  ),
                ),
                value: settingsStore.showRecentMessages,
                onChanged: (newValue) =>
                    settingsStore.showRecentMessages = newValue,
              ),
              SettingsListSwitch(
                title: 'Share crash logs and analytics',
                subtitle: const Text(
                  'Helps improve Frosty. They go through Google\'s Firebase, and crash logs include your Twitch user ID if you\'re logged in.',
                ),
                value: settingsStore.shareCrashLogsAndAnalytics,
                onChanged: (newValue) {
                  settingsStore.shareCrashLogsAndAnalytics = newValue;

                  FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(
                    newValue,
                  );
                  FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(
                    newValue,
                  );
                  FirebasePerformance.instance.setPerformanceCollectionEnabled(
                    newValue,
                  );
                },
              ),
            ],
          );
        },
      ),
      route: const OnboardingWelcome(),
    );
  }
}

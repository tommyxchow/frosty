import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/cache_manager.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:frosty/screens/settings/widgets/release_notes.dart';
import 'package:frosty/screens/settings/widgets/settings_list_switch.dart';
import 'package:frosty/widgets/alert_message.dart';
import 'package:frosty/widgets/frosty_dialog.dart';
import 'package:material_ui/material_ui.dart';

class OtherSettings extends StatefulWidget {
  final SettingsStore settingsStore;

  const OtherSettings({super.key, required this.settingsStore});

  @override
  State<OtherSettings> createState() => _OtherSettingsState();
}

class _OtherSettingsState extends State<OtherSettings> {
  /// Tells Firebase what the sharing setting says now.
  void _applySharing() {
    final share = widget.settingsStore.shareCrashLogsAndAnalytics;
    FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(share);
    FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(share);
    FirebasePerformance.instance.setPerformanceCollectionEnabled(share);
  }

  Future<void> _showConfirmDialog(BuildContext context) {
    return showDialog(
      context: context,
      builder: (context) => FrostyDialog(
        title: 'Reset all settings?',
        message:
            'This also clears your pinned channels, muted words, highlighted chatters, and added chats. You can\'t undo it.',
        actions: [
          TextButton(
            onPressed: Navigator.of(context).pop,
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              HapticFeedback.heavyImpact();

              widget.settingsStore.resetAllSettings();
              _applySharing();

              Navigator.pop(context);

              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: AlertMessage(
                    message: 'All settings reset',
                    centered: false,
                  ),
                ),
              );
            },
            child: const Text('Reset'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.notes_rounded),
          title: const Text('Release notes'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              settings: const RouteSettings(name: ReleaseNotes.routeName),
              builder: (context) => const ReleaseNotes(),
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.delete_outline_rounded),
          title: const Text('Clear image cache'),
          onTap: () async {
            HapticFeedback.lightImpact();

            await CustomCacheManager.instance.emptyCache();
            await CustomCacheManager.removeOrphanedCacheFiles();

            if (!context.mounted) return;

            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: AlertMessage(
                  message: 'Image cache cleared',
                  centered: false,
                ),
              ),
            );
          },
        ),
        ListTile(
          leading: const Icon(Icons.restore_rounded),
          title: const Text('Reset all settings'),
          onTap: () => _showConfirmDialog(context),
        ),
        Observer(
          builder: (_) => SettingsListSwitch(
            title: 'Share crash logs and analytics',
            subtitle: const Text(
              'Helps improve Frosty. They go through Google\'s Firebase, and crash logs include your Twitch user ID if you\'re logged in.',
            ),
            value: widget.settingsStore.shareCrashLogsAndAnalytics,
            onChanged: (newValue) {
              widget.settingsStore.shareCrashLogsAndAnalytics = newValue;
              _applySharing();
            },
          ),
        ),
      ],
    );
  }
}

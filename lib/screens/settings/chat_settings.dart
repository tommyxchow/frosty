import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/addresses.dart';
import 'package:frosty/constants.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:frosty/screens/settings/widgets/settings_list_select.dart';
import 'package:frosty/screens/settings/widgets/settings_list_slider.dart';
import 'package:frosty/screens/settings/widgets/settings_list_switch.dart';
import 'package:frosty/screens/settings/widgets/settings_muted_words.dart';
import 'package:frosty/utils/context_extensions.dart';
import 'package:frosty/widgets/frosty_cached_network_image.dart';
import 'package:frosty/widgets/section_header.dart';
import 'package:frosty/widgets/settings_page_layout.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

class ChatSettings extends StatelessWidget {
  final SettingsStore settingsStore;

  const ChatSettings({super.key, required this.settingsStore});

  @override
  Widget build(BuildContext context) {
    return Observer(
      builder: (context) => SettingsPageLayout(
        children: [
          const SectionHeader('General', isFirst: true),
          SettingsListSwitch(
            title: 'Keep screen on',
            subtitle: const Text(
              'Prevents the screen from sleeping while a channel is open.',
            ),
            value: settingsStore.keepScreenAwake,
            onChanged: (newValue) => settingsStore.keepScreenAwake = newValue,
          ),
          SettingsListSwitch(
            title: 'Autocomplete',
            subtitle: const Text(
              'Shows matching emotes and mentions while typing.',
            ),
            value: settingsStore.autocomplete,
            onChanged: (newValue) => settingsStore.autocomplete = newValue,
          ),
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
          const SectionHeader('Message sizing'),
          ExpansionTile(
            title: const Text('Preview'),
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                child: DefaultTextStyle(
                  style: DefaultTextStyle.of(
                    context,
                  ).style.copyWith(fontSize: settingsStore.fontSize),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: FrostyCachedNetworkImage(
                                imageUrl:
                                    '$twitchBadgePicturesUrl/bbbe0db0-a598-423e-86d0-f9fb98ca1933/3',
                                height:
                                    defaultBadgeSize * settingsStore.badgeScale,
                                width:
                                    defaultBadgeSize * settingsStore.badgeScale,
                              ),
                            ),
                            const TextSpan(text: ' Badge and emote preview. '),
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: FrostyCachedNetworkImage(
                                imageUrl:
                                    '$twitchEmotePicturesUrl/425618/default/dark/3.0',
                                height:
                                    defaultEmoteSize * settingsStore.emoteScale,
                                width:
                                    defaultEmoteSize * settingsStore.emoteScale,
                              ),
                            ),
                          ],
                        ),
                        textScaler: settingsStore.messageScale.textScaler,
                      ),
                      SizedBox(height: settingsStore.messageSpacing),
                      Text(
                        'Hello, here\'s a text preview.',
                        textScaler: settingsStore.messageScale.textScaler,
                      ),
                      SizedBox(height: settingsStore.messageSpacing),
                      Text(
                        'And another one without an emote, for the spacing.',
                        textScaler: settingsStore.messageScale.textScaler,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          SettingsListSlider(
            title: 'Badge scale',
            trailing: '${settingsStore.badgeScale.toStringAsFixed(2)}x',
            value: settingsStore.badgeScale,
            min: 0.25,
            max: 3.0,
            divisions: 11,
            onChanged: (newValue) => settingsStore.badgeScale = newValue,
          ),
          SettingsListSlider(
            title: 'Emote scale',
            trailing: '${settingsStore.emoteScale.toStringAsFixed(2)}x',
            value: settingsStore.emoteScale,
            min: 0.25,
            max: 3.0,
            divisions: 11,
            onChanged: (newValue) => settingsStore.emoteScale = newValue,
          ),
          SettingsListSlider(
            title: 'Message scale',
            trailing: '${settingsStore.messageScale.toStringAsFixed(2)}x',
            value: settingsStore.messageScale,
            min: 0.5,
            max: 2.0,
            divisions: 6,
            onChanged: (newValue) => settingsStore.messageScale = newValue,
          ),
          SettingsListSlider(
            title: 'Message spacing',
            trailing: '${settingsStore.messageSpacing.toStringAsFixed(0)}px',
            value: settingsStore.messageSpacing,
            max: 30.0,
            divisions: 15,
            onChanged: (newValue) => settingsStore.messageSpacing = newValue,
          ),
          SettingsListSlider(
            title: 'Font size',
            trailing: settingsStore.fontSize.toInt().toString(),
            value: settingsStore.fontSize,
            min: 5,
            max: 20,
            divisions: 15,
            onChanged: (newValue) => settingsStore.fontSize = newValue,
          ),
          const SectionHeader('Message appearance'),
          SettingsListSwitch(
            title: 'Show deleted messages',
            subtitle: const Text('Shows what deleted messages said.'),
            value: settingsStore.showDeletedMessages,
            onChanged: (newValue) =>
                settingsStore.showDeletedMessages = newValue,
          ),
          SettingsListSwitch(
            title: 'Show message dividers',
            value: settingsStore.showChatMessageDividers,
            onChanged: (newValue) =>
                settingsStore.showChatMessageDividers = newValue,
          ),
          SettingsListSelect(
            title: 'Timestamps',
            selectedOption: timestampNames[settingsStore.timestampType.index],
            options: timestampNames,
            onChanged: (newValue) => settingsStore.timestampType =
                TimestampType.values[timestampNames.indexOf(newValue)],
          ),
          SettingsListSwitch(
            title: 'Show timestamps on recent messages',
            subtitle: const Text(
              'Shows them on messages from before you opened a chat, '
              'even when timestamps are disabled above.',
            ),
            value: settingsStore.showHistoricalTimestamps,
            onChanged: (newValue) =>
                settingsStore.showHistoricalTimestamps = newValue,
          ),
          SettingsListSwitch(
            title: 'Focus current channel',
            subtitle: const Text(
              'Fades messages from other channels in merged chat, '
              'so the current channel stands out.',
            ),
            value: settingsStore.focusCurrentChannel,
            onChanged: (newValue) =>
                settingsStore.focusCurrentChannel = newValue,
          ),
          const SectionHeader('Delay'),
          SettingsListSwitch(
            title: 'Match chat delay to the video',
            value: settingsStore.autoSyncChatDelay,
            onChanged: (newValue) => settingsStore.autoSyncChatDelay = newValue,
          ),
          if (!settingsStore.autoSyncChatDelay)
            SettingsListSlider(
              title: 'Chat delay',
              trailing: switch (settingsStore.chatDelay.toInt()) {
                1 => '1 second',
                final seconds => '$seconds seconds',
              },
              subtitle:
                  'Shows messages this much later, so chat matches the video.${Platform.isIOS ? ' 15 seconds is recommended for iOS.' : ''}',
              value: settingsStore.chatDelay,
              max: 30.0,
              divisions: 30,
              onChanged: (newValue) => settingsStore.chatDelay = newValue,
            ),
          const SectionHeader('Alerts'),
          SettingsListSwitch(
            title: 'Highlight first-time chatters',
            value: settingsStore.highlightFirstTimeChatter,
            onChanged: (newValue) =>
                settingsStore.highlightFirstTimeChatter = newValue,
          ),
          SettingsListSwitch(
            title: 'Show notices',
            subtitle: const Text(
              'Shows notices such as subs, announcements, and raids.',
            ),
            value: settingsStore.showUserNotices,
            onChanged: (newValue) => settingsStore.showUserNotices = newValue,
          ),
          const SectionHeader('Layout'),
          SettingsListSwitch(
            title: 'Emote menu on left',
            subtitle: const Text(
              'Places the emote menu button on the left side.',
            ),
            value: settingsStore.emoteMenuButtonOnLeft,
            onChanged: (newValue) =>
                settingsStore.emoteMenuButtonOnLeft = newValue,
          ),
          SettingsListSwitch(
            title: 'Remember chat tabs',
            subtitle: const Text(
              'Keeps the chats you added when you open another channel.',
            ),
            value: settingsStore.persistChatTabs,
            onChanged: (newValue) {
              settingsStore.persistChatTabs = newValue;
              if (!newValue) {
                settingsStore.secondaryTabs = [];
              }
            },
          ),
          const SectionHeader('Landscape'),
          SettingsListSwitch(
            title: 'Chat on left side',
            value: settingsStore.landscapeChatLeftSide,
            onChanged: (newValue) =>
                settingsStore.landscapeChatLeftSide = newValue,
          ),
          SettingsListSwitch(
            title: 'Force vertical chat',
            subtitle: const Text(
              'Keeps chat below the video. Made for large screens.',
            ),
            value: settingsStore.landscapeForceVerticalChat,
            onChanged: (newValue) =>
                settingsStore.landscapeForceVerticalChat = newValue,
          ),
          SettingsListSelect(
            title: 'Notch fill',
            subtitle: 'Uses the space beside the camera, on the side you pick.',
            selectedOption:
                landscapeCutoutNames[settingsStore.landscapeCutout.index],
            options: landscapeCutoutNames,
            onChanged: (newValue) => settingsStore.landscapeCutout =
                LandscapeCutoutType.values[landscapeCutoutNames.indexOf(
                  newValue,
                )],
          ),
          SettingsListSlider(
            title: 'Chat overlay opacity',
            trailing:
                '${(settingsStore.fullScreenChatOverlayOpacity * 100).toStringAsFixed(0)}%',
            subtitle: "How solid the chat's background is over the video.",
            value: settingsStore.fullScreenChatOverlayOpacity,
            divisions: 10,
            onChanged: (newValue) =>
                settingsStore.fullScreenChatOverlayOpacity = newValue,
          ),
          const SectionHeader('Filtering'),
          SettingsMutedWords(settingsStore: settingsStore),
          SettingsListSwitch(
            title: 'Match whole words',
            subtitle: const Text('Muting "cat" then doesn\'t hide "category".'),
            value: settingsStore.matchWholeWord,
            onChanged: (newValue) => settingsStore.matchWholeWord = newValue,
          ),
          const SectionHeader('Emotes and badges'),
          SettingsListSwitch(
            title: 'Twitch emotes',
            value: settingsStore.showTwitchEmotes,
            onChanged: (newValue) => settingsStore.showTwitchEmotes = newValue,
          ),
          SettingsListSwitch(
            title: 'Twitch badges',
            value: settingsStore.showTwitchBadges,
            onChanged: (newValue) => settingsStore.showTwitchBadges = newValue,
          ),
          SettingsListSwitch(
            title: '7TV emotes',
            value: settingsStore.show7TVEmotes,
            onChanged: (newValue) => settingsStore.show7TVEmotes = newValue,
          ),
          SettingsListSwitch(
            title: 'BTTV emotes',
            value: settingsStore.showBTTVEmotes,
            onChanged: (newValue) => settingsStore.showBTTVEmotes = newValue,
          ),
          SettingsListSwitch(
            title: 'BTTV badges',
            value: settingsStore.showBTTVBadges,
            onChanged: (newValue) => settingsStore.showBTTVBadges = newValue,
          ),
          SettingsListSwitch(
            title: 'FFZ emotes',
            value: settingsStore.showFFZEmotes,
            onChanged: (newValue) => settingsStore.showFFZEmotes = newValue,
          ),
          SettingsListSwitch(
            title: 'FFZ badges',
            value: settingsStore.showFFZBadges,
            onChanged: (newValue) => settingsStore.showFFZBadges = newValue,
          ),
          SettingsListSwitch(
            title: 'Animated emotes',
            subtitle: const Text('Plays emotes and badges that move.'),
            value: settingsStore.animateEmotes,
            onChanged: (newValue) => settingsStore.animateEmotes = newValue,
          ),
        ],
      ),
    );
  }
}

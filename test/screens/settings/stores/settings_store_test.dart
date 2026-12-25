import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';

import '../../../support/cases.dart';

typedef _Save = Map<String, dynamic>;

/// What the app would write to the phone for [settings].
_Save _saved(SettingsStore settings) =>
    jsonDecode(jsonEncode(settings)) as _Save;

void _reset(SettingsStore settings, String group) => switch (group) {
  'general' => settings.resetGeneralSettings(),
  'video' => settings.resetVideoSettings(),
  'chat' => settings.resetChatSettings(),
  'other' => settings.resetOtherSettings(),
  'remembered layout' => settings.resetGlobalConfigs(),
  'everything' => settings.resetAllSettings(),
  _ => throw ArgumentError('Unknown group $group'),
};

void main() {
  runCases('sign-in/settings-reading', (c) {
    expect(c.then.keys, everyElement(isIn(['opens', 'settings', 'delay'])));
    if (c.then['opens'] == false) {
      expect(() => SettingsStore.fromJson(c.given as _Save), throwsA(anything));
      return;
    }
    final settings = SettingsStore.fromJson(c.given as _Save);
    expect(_saved(settings), c.then['settings']);
    if (c.then['delay'] case final delay?) {
      expect(settings.effectiveChatDelay, delay);
    }
  });

  final reading = loadCases('sign-in/settings-reading');
  _Save settingsAfter(String name) =>
      reading.singleWhere((c) => c.name == name).then['settings'] as _Save;
  final defaults = settingsAfter('a new install has every default');
  final changed = settingsAfter(
    'every changed setting is read back as it was saved',
  );

  test('the case where every setting is changed really changes every one', () {
    expect(
      [
        for (final name in defaults.keys)
          if ('${defaults[name]}' == '${changed[name]}') name,
      ],
      ['nativePlayerV52Migrated'],
    );
  });

  runCases('sign-in/settings-reset', (c) {
    final settings = SettingsStore.fromJson({...changed});
    for (final step in c.when) {
      _reset(settings, step['reset'] as String);
    }
    expect(_saved(settings), {
      ...changed,
      for (final name in c.then['backToDefault'] as List)
        name as String: defaults[name],
    });
  });

  runCases('sign-in/chat-delay', (c) {
    expect(c.then.keys, everyElement(isIn(['delay', 'delayWithAutoSync'])));
    final settings = SettingsStore()
      ..autoSyncChatDelay = c.given['autoSync'] as bool
      ..chatDelay = c.given['chosen'] as double;
    if (c.given['measured'] case final double measured) {
      settings.syncedChatDelay = measured;
    }
    for (final step in c.when) {
      _reset(settings, step['reset'] as String);
    }
    expect(settings.effectiveChatDelay, c.then['delay']);
    if (c.then['delayWithAutoSync'] case final delay?) {
      settings.autoSyncChatDelay = true;
      expect(settings.effectiveChatDelay, delay);
    }
  });
}

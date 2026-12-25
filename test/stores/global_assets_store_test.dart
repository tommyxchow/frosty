import 'package:flutter_test/flutter_test.dart';
import 'package:mobx/mobx.dart';

import '../screens/channel/chat/fake_emotes.dart';
import '../support/cases.dart';
import '../support/test_app.dart';

void main() {
  runWidgetCases('chat-tabs/global-emotes', (tester, c) async {
    await withApp(tester, (app) async {
      final store = app.globalAssets;

      for (final step in c.when) {
        final off = step['off'] as List? ?? const [];
        offer(
          app.http,
          c.given['offered'],
          down: step['down'] as List? ?? const [],
        );
        final load = switch (step['do']) {
          'open chats' => store.ensureLoaded,
          'reload' => store.refresh,
          final other => throw ArgumentError('Unknown step $other'),
        };
        await tester.pumpThrough(
          Future.wait([
            for (var i = 0; i < (step['count'] as int? ?? 1); i++)
              load(
                showTwitchEmotes: !off.contains('twitch emotes'),
                showTwitchBadges: !off.contains('twitch badges'),
                show7TVEmotes: !off.contains('7tv emotes'),
                showBTTVEmotes: !off.contains('bttv emotes'),
                showBTTVBadges: !off.contains('bttv badges'),
                showFFZEmotes: !off.contains('ffz emotes'),
                showFFZBadges: !off.contains('ffz badges'),
              ),
          ]),
        );
      }

      final then = c.then;
      expect(asked(app.http.requests), then['asked'], reason: 'asked');
      expect(sources(store.globalEmoteMap), then['emotes'], reason: 'emotes');
      expect(badgeSources(store.twitchGlobalBadges), then['badges']);
      expect(
        {
          for (final person in {
            ...store.bttvBadges.keys,
            ...store.ffzBadges.keys,
          })
            person: [
              ?store.bttvBadges[person]?.name,
              for (final badge in store.ffzBadges[person] ?? []) badge.name,
            ],
        },
        then['people'],
        reason: 'people with a badge',
      );
      expect(
        app.phone.firebase.errors.where(
          (report) => report.reason == 'Global asset fetch failed',
        ),
        hasLength(then['reports']),
        reason: 'crash reports',
      );
      expect((store.isLoaded, store.isLoading), (true, false));
    });
  });

  testWidgets('each service shows its emotes as soon as they arrive', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      offer(
        app.http,
        {
          'twitch global': ['waveTwitch'],
          '7tv global': ['wave7TV'],
          'bttv global': ['waveBTTV'],
          'ffz global': ['waveFFZ'],
        },
        slow: {
          'ffz global': 1,
          'bttv global': 2,
          '7tv global': 3,
          'twitch global': 4,
        },
      );
      // Collected the way a screen does, by being told of each change.
      final seen = <Set<String>>[];
      app.onClose(
        autorun(
          (_) => seen.add({...app.globalAssets.globalEmoteMap.keys}),
        ).call,
      );

      app.globalAssets.ensureLoaded().ignore();
      for (var second = 0; second < 5; second++) {
        await tester.pump(const Duration(seconds: 1));
      }

      expect(seen, [
        <String>{},
        {'waveFFZ'},
        {'waveFFZ', 'waveBTTV'},
        {'waveFFZ', 'waveBTTV', 'wave7TV'},
        {'waveFFZ', 'waveBTTV', 'wave7TV', 'waveTwitch'},
      ]);
    });
  });

  testWidgets('global emotes say when they are loading and when they are in', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final store = app.globalAssets;
      expect((store.isLoaded, store.isLoading), (false, false));

      final loading = store.ensureLoaded();
      expect((store.isLoaded, store.isLoading), (false, true));

      await tester.pumpThrough(loading);
      expect((store.isLoaded, store.isLoading), (true, false));
    });
  });
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/badges.dart';
import 'package:frosty/models/emotes.dart';
import 'package:frosty/screens/channel/chat/stores/chat_assets_store.dart';
import 'package:mobx/mobx.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/cases.dart';
import '../../../support/fake_emotes.dart';
import '../../../support/records.dart';
import '../../../support/test_app.dart';

const _channelIds = {'Maple': '2002', 'Birch': '3003', 'Cedar': '4004'};

const _settings = {
  'twitch emotes': 'showTwitchEmotes',
  'twitch badges': 'showTwitchBadges',
  '7tv emotes': 'show7TVEmotes',
  'bttv emotes': 'showBTTVEmotes',
  'bttv badges': 'showBTTVBadges',
  'ffz emotes': 'showFFZEmotes',
  'ffz badges': 'showFFZBadges',
};

/// Saved settings with the kinds in [off] turned off.
Map<String, dynamic> _without(List<dynamic> off) => {
  for (final kind in off)
    _settings[kind] ?? (throw ArgumentError('No setting $kind')): false,
};

void main() {
  runWidgetCases('chat-tabs/emote-names', (tester, c) async {
    await withApp(tester, (app) async {
      offer(app.http, c.given['offered']);
      final assets = await app.openAssets();
      await tester.pumpThrough(assets.load());
      late Map<String, String> emotes;
      app.onClose(autorun((_) => emotes = sources(assets.emoteToObject)).call);

      for (final step in c.when) {
        switch (step['do']) {
          case '7tv adds':
            assets.addChannelEmote(emoteFrom('7tv channel: ${step['name']}'));
          case '7tv removes':
            assets.removeChannelEmote(step['name']);
          case final other:
            throw ArgumentError('Unknown step $other');
        }
      }

      expect(emotes, c.then);
    });
  });

  runWidgetCases('chat-tabs/channel-emotes', (tester, c) async {
    await withApp(tester, (app) async {
      final assets = await app.openAssets();
      // Collected the way a screen does, so a change that goes unannounced
      // shows up as an old answer.
      late Map<String, String> emotes, badges;
      app.onClose(
        autorun((_) {
          emotes = sources(assets.emoteToObject);
          badges = badgeSources(assets.twitchBadgesToObject);
        }).call,
      );

      for (final step in c.when) {
        switch (step['do']) {
          case 'load':
            offer(
              app.http,
              c.given['offered'],
              down: step['down'] as List? ?? const [],
              slow: step['slow'] as Map<String, dynamic>? ?? const {},
            );
            final loading = assets.load(off: step['off'] as List? ?? const []);
            if (step['slow'] == null) await tester.pumpThrough(loading);
          case 'wait':
            await tester.pumpSeconds(step['seconds']);
          case final other:
            throw ArgumentError('Unknown step $other');
        }
      }

      final then = c.then;
      expect(
        asked(app.http.requests).where((list) => list.contains('channel')),
        then['asked'],
        reason: 'asked',
      );
      expect(emotes, then['emotes'], reason: 'emotes');
      expect(badges, then['badges'], reason: 'badges');
    });
  });

  runWidgetCases('chat-tabs/turned-off', (tester, c) async {
    await withApp(tester, settings: _without(c.given['off']), (app) async {
      app.openChat();
      await tester.pumpSeconds(1);
      expect(asked(app.http.requests), c.then['asked']);
    });
  });

  runWidgetCases('chat-tabs/emote-menu', (tester, c) async {
    await withApp(tester, (app) async {
      final given = c.given;
      offer(app.http, given['offered']);
      _answerEmoteSets(app, given['sets'], given['owners']);
      final assets = await app.openAssets();
      var failed = false;

      for (final step in c.when) {
        switch (step['do']) {
          case 'load':
            await tester.pumpThrough(assets.load());
          case 'twitch lists my sets':
            final loading = assets.userEmotesFuture(
              emoteSets: [...step['sets']],
              headers: const {},
              onError: _noEmotes,
            );
            try {
              await tester.pumpThrough(loading);
            } catch (_) {
              failed = true;
            }
          case final other:
            throw ArgumentError('Unknown step $other');
        }
      }

      List<String> names(List<Emote> emotes) => [
        for (final emote in emotes) emote.name,
      ];
      expect({
        'twitch': [
          for (final MapEntry(key: title, value: emotes)
              in assets.userEmoteSectionToEmotes.entries)
            {'title': title, 'emotes': names(emotes)},
        ],
        '7tv': names(assets.sevenTVEmotes),
        'bttv': names(assets.bttvEmotes),
        'ffz': names(assets.ffzEmotes),
        'mine': sources(assets.userEmoteToObject),
        'failed': failed,
      }, c.then);
    });
  });

  runWidgetCases('chat-tabs/recent-emotes', (tester, c) async {
    final saved = [
      for (final each in c.given['saved']) jsonEncode(emoteFrom(each)),
    ];
    await withApp(tester, preferences: {'recent_emotes': saved}, (app) async {
      final chats = {
        for (final channel in c.given['open'])
          channel: app.openChat(
            channelId: _channelIds[channel]!,
            login: channel.toLowerCase(),
            name: channel,
          ),
      };
      await tester.pump();

      for (final step in c.when) {
        final chat = chats[step['chat']]!;
        switch (step['do']) {
          case 'pick':
            chat.addEmote(emoteFrom(step['emote']));
          case 'clear':
            chat.assetsStore.recentEmotes.clear();
          case final other:
            throw ArgumentError('Unknown step $other');
        }
      }

      expect(
        {
          for (final MapEntry(key: channel, value: chat) in chats.entries)
            channel: [...chat.assetsStore.recentEmotes.map(describe)],
        },
        c.then['recent'],
        reason: 'recent',
      );
      final prefs = await SharedPreferences.getInstance();
      expect(
        [
          for (final json in prefs.getStringList('recent_emotes')!)
            describe(Emote.fromJson(jsonDecode(json))),
        ],
        c.then['saved'],
        reason: 'saved',
      );
    });
  });

  runWidgetCases('chat-tabs/shared-chat-emotes', (tester, c) async {
    final given = c.given;
    final settings = _without(given['off'] as List? ?? const []);
    await withApp(tester, settings: settings, (app) async {
      final slow = given['slow'] as Map? ?? const {};
      final down = given['down'] as Map? ?? const {};
      final unknown = given['unknown'] as List? ?? const [];
      (given['offered'] as Map).forEach((channel, offered) {
        offer(
          app.http,
          offered,
          channelId: _channelIds[channel]!,
          down: down[channel] ?? const [],
          slow: slow[channel] ?? const {},
          badgeTitle: channel,
        );
      });
      for (final MapEntry(key: channel, value: id) in _channelIds.entries) {
        app.http.mock.onGet(
          'https://api.twitch.tv/helix/users',
          queryParameters: {'id': id},
          (server) => server.reply(
            200,
            reply([
              if (!unknown.contains(channel)) userJson(id: id, name: channel),
            ]),
          ),
        );
      }
      void answerSession(List<dynamic> channels) => answerSharedChat(app.http, [
        for (final channel in channels) _channelIds[channel]!,
      ]);
      // Without a session Twitch is down, since nothing answers.
      if (given['session'] case final List<dynamic> channels) {
        answerSession(channels);
      }

      final chat = app.openChat(login: 'maple', name: 'Maple');
      final server = app.sockets.chat;
      await tester.pumpUntil(
        () => server.received.contains('JOIN #maple'),
        waitingFor: 'the app to join',
      );
      await tester.pumpSeconds(1);

      for (final step in c.when) {
        switch (step['do']) {
          case 'message':
            final line = chatLine(
              'Good morning',
              channel: 'maple',
              tags: {if (step['shared']) 'source-room-id': '3003'},
            );
            server.send('$line\r\n');
            await tester.pumpUntilCaughtUp(server.latest);
          case 'session becomes':
            answerSession(step['channels']);
          case 'reload':
            // What a reconnect and a changed emote setting both do.
            chat.getAssets().ignore();
          case final other:
            throw ArgumentError('Unknown step $other');
        }
        await tester.pumpSeconds(step['seconds'] ?? 1);
      }

      final assets = chat.assetsStore;
      final then = c.then;
      final guests = [
        for (final request in app.http.requests)
          if (request.path.endsWith('/chat/emotes'))
            for (final MapEntry(key: channel, value: id) in _channelIds.entries)
              if (request.queryParameters['broadcaster_id'] == id) channel,
      ];
      expect(guests, then['asked'], reason: 'asked');
      expect(sources(assets.emoteToObject), then['emotes'], reason: 'emotes');
      expect(
        badgeSources(assets.twitchBadgesToObject),
        then['badges'],
        reason: 'badges',
      );
      expect(
        [
          for (final user in assets.channelIdToUserTwitch.values)
            user.displayName,
        ],
        then['people'],
        reason: 'people',
      );
    });
  });

  testWidgets('asking again for a shared chat loads only who is new', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final assets = await app.openAssets();
      Future<List<String>> askWith(List<String> channels) async {
        answerSharedChat(app.http, [
          for (final channel in channels) _channelIds[channel]!,
        ]);
        app.http.requests.clear();
        await tester.pumpThrough(
          assets.fetchSharedChatAssets(
            channelId: _channelIds['Maple']!,
            headers: const {},
            onEmoteError: _noEmotes,
            onBadgeError: (Object _) => <String, ChatBadge>{},
          ),
        );
        return [
          for (final request in app.http.requestsTo(
            'https://api.twitch.tv/helix/chat/emotes',
          ))
            for (final MapEntry(key: channel, value: id) in _channelIds.entries)
              if (request.queryParameters['broadcaster_id'] == id) channel,
        ];
      }

      expect(await askWith(['Maple', 'Birch']), ['Maple', 'Birch']);
      expect(await askWith(['Maple', 'Birch', 'Cedar']), ['Cedar']);
    });
  });

  // The same bug as "emotes turned on after the first chat do not load" in
  // chat-tabs/global-emotes, seen from the setting itself.
  testWidgets('turning BetterTTV on in an open chat brings only the channel '
      'emotes', (tester) async {
    await withApp(tester, settings: {'showBTTVEmotes': false}, (app) async {
      offer(app.http, {
        'bttv global': ['waveBTTV'],
        'bttv channel': ['treeBTTV'],
      });
      final assets = app.openChat().assetsStore;
      await tester.pumpSeconds(1);
      expect(assets.emoteToObject, isEmpty);

      app.settings.showBTTVEmotes = true;
      await tester.pumpSeconds(1);

      expect(sources(assets.emoteToObject), {'treeBTTV': 'bttv channel'});
    });
  });

  runWidgetCase(
    'chat-tabs/known-bugs',
    'signing out leaves your own emotes in an open chat',
    (tester, c) async {
      await withApp(tester, (app) async {
        await app.signIn();
        _answerEmoteSets(
          app,
          {
            '11': {
              'type': 'subscriptions',
              'owner': '1001',
              'emotes': ['rowanHi'],
            },
          },
          {'1001': 'Rowan'},
        );
        app.http.mock.onPost(
          'https://id.twitch.tv/oauth2/token',
          (server) => server.reply(200, {'access_token': 'FAKE-GUEST-TOKEN'}),
        );
        final assets = app.openChat().assetsStore;
        final server = app.sockets.chat;
        await tester.pumpUntil(
          () => server.received.contains('NICK willow'),
          waitingFor: 'the app to join as Willow',
        );
        server.send('@emote-sets=11 :tmi.twitch.tv GLOBALUSERSTATE\r\n');
        await tester.pumpUntilCaughtUp(server.latest);
        await tester.pumpSeconds(1);
        expect(sources(assets.userEmoteToObject), {'rowanHi': 'twitch sub'});

        await tester.pumpThrough(app.auth.logout());
        await tester.pumpUntil(
          () => server.received.contains('NICK justinfan888'),
          waitingFor: 'the app to come back as a guest',
        );

        expect(app.auth.isLoggedIn, isFalse);
        expect(sources(assets.userEmoteToObject), {'rowanHi': 'twitch sub'});
      });
    },
  );

  testWidgets('a recent emote is saved with everything needed to draw it', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final assets = await app.openAssets();
      assets.recentEmotes.add(
        const Emote(
          name: 'treeWave',
          realName: 'treeWaveOriginal',
          width: 28,
          height: 32,
          zeroWidth: true,
          url: 'https://example.com/treeWave.webp',
          type: EmoteType.sevenTVChannel,
          ownerDisplayName: 'Rowan',
          ownerUsername: 'rowan',
          ownerId: '1001',
        ),
      );

      // An update has to read what the version before it saved.
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getStringList('recent_emotes')!.single), {
        'name': 'treeWave',
        'realName': 'treeWaveOriginal',
        'width': 28,
        'height': 32,
        'zeroWidth': true,
        'url': 'https://example.com/treeWave.webp',
        'type': 'sevenTVChannel',
        'ownerDisplayName': 'Rowan',
        'ownerUsername': 'rowan',
        'ownerId': '1001',
      });
    });
  });

  testWidgets('recent emotes stop being saved once the chat is closed', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final assets = app.newAssets();
      await tester.pumpThrough(assets.init());
      assets.dispose();
      assets.recentEmotes.add(emoteFrom('7tv channel: treeWave'));

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('recent_emotes'), isEmpty);
    });
  });

  runWidgetCase(
    'chat-tabs/known-bugs',
    'one unreadable recent emote loses all of them',
    (tester, c) async {
      await withApp(
        tester,
        preferences: {
          'recent_emotes': [
            jsonEncode(emoteFrom('7tv channel: treeWave')),
            '{"name": "leafSpin", "type": "aServiceThatIsGone"}',
          ],
        },
        (app) async {
          final assets = app.newAssets();
          await expectLater(
            tester.pumpThrough(assets.init()),
            throwsA(anything),
          );
          expect(assets.recentEmotes, isEmpty);
          expect(assets.dispose, throwsA(anything));
        },
      );
    },
  );

  runWidgetCase(
    'chat-tabs/known-bugs',
    'leaving a chat in the moment it opens ends in an error',
    (tester, c) async {
      await withApp(tester, (app) async {
        final assets = app.newAssets();
        final loading = assets.init();
        expect(assets.dispose, throwsA(anything));

        await tester.pumpThrough(loading);
        assets.dispose();
      });
    },
  );

  testWidgets("the channel's own FrankerFaceZ badges and 7TV set are kept", (
    tester,
  ) async {
    await withApp(tester, (app) async {
      app.http.mock.onGet(
        'https://api.frankerfacez.com/v1/room/id/2002',
        (server) => server.reply(200, {
          'room': {
            'set': 1,
            'vip_badge': {'1': 'https://example.com/vip.png'},
            'mod_urls': {'1': 'https://example.com/mod.png'},
          },
          'sets': {
            '1': {'emoticons': <Object>[]},
          },
        }),
      );
      final assets = await app.openAssets();
      expect((assets.ffzRoomInfo, assets.sevenTvEmoteSetId), (null, null));

      await tester.pumpThrough(assets.load());

      expect(
        assets.ffzRoomInfo?.vipBadge?.url1x,
        'https://example.com/vip.png',
      );
      expect(assets.ffzRoomInfo?.modUrls?.url1x, 'https://example.com/mod.png');
      expect(assets.sevenTvEmoteSetId, 'emote-set-1');
    });
  });
}

List<Emote> _noEmotes(Object _) => [];

/// [sets] are Twitch's emote sets by id, and [owners] the channels behind them
/// by id. A set or owner that is missing is one Twitch doesn't know.
void _answerEmoteSets(
  TestApp app,
  Map<String, dynamic> sets,
  Map<String, dynamic> owners,
) {
  answerEmoteSets(app.http, {
    for (final MapEntry(key: id, value: set) in sets.entries)
      id: [
        for (final name in set['emotes'])
          {'name': name, 'type': set['type'], 'owner': set['owner']},
      ],
  });
  app.http.mock.onGet(
    'https://api.twitch.tv/helix/users',
    (server) => server.reply(200, reply([])),
  );
  owners.forEach((id, name) {
    app.http.mock.onGet(
      'https://api.twitch.tv/helix/users',
      queryParameters: {'id': id},
      (server) => server.reply(200, reply([userJson(id: id, name: name)])),
    );
  });
}

extension on TestApp {
  ChatAssetsStore newAssets() => ChatAssetsStore(
    twitchApi: twitchApi,
    bttvApi: bttvApi,
    ffzApi: ffzApi,
    sevenTVApi: sevenTVApi,
    globalAssetsStore: globalAssets,
  );

  /// The emotes and badges of one chat, closed when the test ends.
  Future<ChatAssetsStore> openAssets() async {
    final assets = newAssets();
    await tester.pumpThrough(assets.init());
    onClose(assets.dispose);
    return assets;
  }
}

extension on ChatAssetsStore {
  /// Loads what works in Maple's chat, without the kinds in [off].
  Future<void> load({List<dynamic> off = const []}) => assetsFuture(
    channelId: _channelIds['Maple']!,
    headers: const {},
    onEmoteError: _noEmotes,
    onBadgeError: (Object _) => <String, ChatBadge>{},
    showTwitchEmotes: !off.contains('twitch emotes'),
    showTwitchBadges: !off.contains('twitch badges'),
    show7TVEmotes: !off.contains('7tv emotes'),
    showBTTVEmotes: !off.contains('bttv emotes'),
    showBTTVBadges: !off.contains('bttv badges'),
    showFFZEmotes: !off.contains('ffz emotes'),
    showFFZBadges: !off.contains('ffz badges'),
  );
}

extension on WidgetTester {
  /// Moves the app's clock in small steps, since an answer that arrives can
  /// lead to another request.
  Future<void> pumpSeconds(num seconds) async {
    for (var i = 0; i < seconds * 10; i++) {
      await pump(const Duration(milliseconds: 100));
    }
  }
}

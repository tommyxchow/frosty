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
      answerOwnedEmoteSets(app.http, given['sets'], given['owners']);
      final assets = await app.openAssets();
      var failed = false;

      for (final step in c.when) {
        switch (step['do']) {
          case 'load':
            await tester.pumpThrough(assets.load());
          case 'twitch lists my sets':
            for (final id in step['down'] as List? ?? const []) {
              app.http.mock.onGet(
                'https://api.twitch.tv/helix/chat/emotes/set',
                queryParameters: {'emote_set_id': id},
                (server) => server.reply(500, {'message': 'Down'}),
              );
            }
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

  runWidgetCases('chat-tabs/every-emote', (tester, c) async {
    await withApp(tester, (app) async {
      final given = c.given;
      final down = [...?given['down'] as List?];
      final maple = _channelIds['Maple']!;
      offer(
        app.http,
        {'twitch channel': given['channel']},
        down: [if (down.remove('channel')) 'twitch channel'],
      );
      final sets = given['sets'] as Map<String, dynamic>;
      answerOwnedEmoteSets(app.http, sets, given['owners']);
      for (final MapEntry(key: id, value: set) in sets.entries) {
        if (set['down'] != true) continue;
        app.http.mock.onGet(
          'https://api.twitch.tv/helix/chat/emotes/set',
          queryParameters: {'emote_set_id': id},
          (server) => server.reply(500, {'message': 'Down'}),
        );
      }
      answerUserEmotes(
        app.http,
        pages: [
          for (final page in given['mine']) [...page],
        ],
        following: {
          maple: [...given['following']],
          for (final MapEntry(key: id, value: emotes) in {
            ...?given['followingElsewhere'] as Map?,
          }.entries)
            id: [...emotes],
        },
        down: [for (final it in down) it == 'following' ? maple : it],
      );

      final assets = await app.openAssets();
      late List<Json> menu;
      late Map<String, Emote> mine;
      app.onClose(
        autorun((_) {
          mine = assets.userEmoteToObject;
          menu = [
            for (final MapEntry(key: title, value: emotes)
                in assets.userEmoteSectionToEmotes.entries)
              {
                'title': title,
                'emotes': [for (final emote in emotes) emote.name],
              },
          ];
        }).call,
      );
      assets.load().ignore();
      assets
          .userEmotesFuture(
            emoteSets: [...sets.keys],
            headers: const {},
            onError: _noEmotes,
          )
          .ignore();
      assets
          .loadMoreUserEmotes(
            userId: '9001',
            channelId: maple,
            isStillWanted: () => true,
          )
          .ignore();
      await tester.pumpSeconds(9);

      expect({
        'menu': menu,
        'canWrite': [...mine.keys],
        if (c.then['kindOfSmile'] != null)
          'kindOfSmile': sourceOf(mine['smile']!),
      }, c.then);
    });
  });

  testWidgets("one account's emotes are gone while the next one's load", (
    tester,
  ) async {
    await withApp(tester, (app) async {
      answerUserEmotes(
        app.http,
        pages: [
          [
            {'name': 'hyped', 'type': 'hypetrain', 'owner': '1001'},
          ],
        ],
      );
      final assets = await app.openAssets();
      Future<void> loadFor(String userId) => assets.loadMoreUserEmotes(
        userId: userId,
        channelId: _channelIds['Maple']!,
        isStillWanted: () => true,
      );
      await tester.pumpThrough(loadFor('9001'));
      expect(assets.userEmoteToObject.keys, ['hyped']);

      loadFor('1002').ignore();
      expect(assets.userEmoteToObject, isEmpty);
      await tester.pumpSeconds(1);
      expect(assets.userEmoteToObject, isEmpty);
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
            if (step['channels'] case final List<dynamic> channels) {
              answerSession(channels);
            } else {
              app.http.mock.onGet(
                'https://api.twitch.tv/helix/shared_chat/session',
                (server) => server.reply(500, {'message': 'Down'}),
              );
            }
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

      expect(await askWith(['Maple', 'Birch']), ['Birch']);
      expect(await askWith(['Maple', 'Birch', 'Cedar']), ['Cedar']);
    });
  });

  testWidgets('a channel that left 7TV has none of its emotes on a reload', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      offer(app.http, {
        '7tv channel': ['treeWave'],
        'bttv channel': ['leafSpin'],
      });
      final assets = await app.openAssets();
      await tester.pumpThrough(assets.load());
      app.http.mock.onGet(
        'https://7tv.io/v3/users/twitch/2002',
        (server) => server.reply(404, {'error': 'Unknown User'}),
      );
      await tester.pumpThrough(assets.load());

      expect(sources(assets.emoteToObject), {'leafSpin': 'bttv channel'});
      expect(assets.sevenTvEmoteSetId, isNull);
    });
  });

  testWidgets("an emote added on 7TV that the app can't show stays text", (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final assets = await app.openAssets();
      assets.addChannelEmote(
        const Emote(
          name: 'treeWave',
          zeroWidth: false,
          url: '',
          type: EmoteType.sevenTVChannel,
        ),
      );

      expect(assets.emoteToObject, isEmpty);
    });
  });

  testWidgets('an answer from before a service was turned off is ignored', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final assets = await app.openAssets();
      offer(
        app.http,
        {
          '7tv channel': ['treeWave'],
          'bttv channel': ['leafSpin'],
        },
        slow: {'7tv channel': 1},
      );
      assets.load().ignore();
      await tester.pumpSeconds(0.5);
      assets.load(off: ['7tv emotes']).ignore();
      await tester.pumpSeconds(1);

      expect(sources(assets.emoteToObject), {'leafSpin': 'bttv channel'});
    });
  });

  testWidgets('turning BetterTTV on in an open chat brings all of its emotes', (
    tester,
  ) async {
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

      expect(sources(assets.emoteToObject), {
        'waveBTTV': 'bttv global',
        'treeBTTV': 'bttv channel',
      });
    });
  });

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

  testWidgets('one unreadable recent emote is skipped', (tester) async {
    await withApp(
      tester,
      preferences: {
        'recent_emotes': [
          jsonEncode(emoteFrom('7tv channel: treeWave')),
          '{"name": "leafSpin", "type": "aServiceThatIsGone"}',
          'not even JSON',
          jsonEncode(emoteFrom('7tv channel: rootDance')),
        ],
      },
      (app) async {
        final assets = await app.openAssets();

        expect(assets.recentEmotes.map(describe), [
          '7tv channel: treeWave',
          '7tv channel: rootDance',
        ]);
      },
    );
  });

  testWidgets('an emote picked before the recent ones load is kept', (
    tester,
  ) async {
    await withApp(
      tester,
      preferences: {
        'recent_emotes': [
          jsonEncode(emoteFrom('7tv channel: treeWave')),
          jsonEncode(emoteFrom('7tv channel: rootDance')),
        ],
      },
      (app) async {
        final assets = app.newAssets();
        final loading = assets.init();
        assets.recentEmotes.add(emoteFrom('7tv channel: rootDance'));
        await tester.pumpThrough(loading);

        expect(assets.recentEmotes.map(describe), [
          '7tv channel: rootDance',
          '7tv channel: treeWave',
        ]);
      },
    );
  });

  testWidgets('a chat can close before its recent emotes load', (tester) async {
    await withApp(tester, (app) async {
      final assets = app.newAssets();
      final loading = assets.init();
      assets.dispose();
      await tester.pumpThrough(loading);
    });
  });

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

  testWidgets(
    "an older answer about the user's emotes doesn't undo a newer one",
    (tester) async {
      await withApp(tester, (app) async {
        void answer(String set, {int seconds = 0}) => app.http.mock.onGet(
          'https://api.twitch.tv/helix/chat/emotes/set',
          queryParameters: {'emote_set_id': set},
          (server) => server.reply(
            200,
            reply([
              {'id': set, 'name': 'wave$set', 'emote_type': 'globals'},
            ]),
            delay: Duration(seconds: seconds),
          ),
        );
        final assets = await app.openAssets();
        void connect(List<String> sets) => assets
            .userEmotesFuture(
              emoteSets: sets,
              headers: const {},
              onError: _noEmotes,
            )
            .ignore();

        answer('1', seconds: 3);
        connect(['1']);
        await tester.pumpSeconds(1);
        answer('1');
        answer('2');
        connect(['1', '2']);
        await tester.pumpSeconds(5);

        expect(assets.userEmoteToObject.keys, ['wave1', 'wave2']);
      });
    },
  );

  testWidgets('sixty emote sets take three requests, and their channels one '
      'more each', (tester) async {
    await withApp(tester, (app) async {
      final sets = [for (var i = 1; i <= 60; i++) '$i'];
      answerOwnedEmoteSets(
        app.http,
        {
          for (final id in sets)
            id: {
              'type': 'subscriptions',
              'owner': '10$id',
              'emotes': ['wave$id'],
            },
        },
        {for (final id in sets) '10$id': 'Tree$id'},
      );
      final assets = await app.openAssets();
      app.http.requests.clear();
      Future<void> connect() => tester.pumpThrough(
        assets.userEmotesFuture(
          emoteSets: sets,
          headers: const {},
          onError: _noEmotes,
        ),
      );

      await connect();
      expect(assets.userEmoteToObject, hasLength(60));
      expect(assets.userEmoteSectionToEmotes['Tree60']?.single.name, 'wave60');
      expect(app.http.requests, hasLength(6));
      expect(
        [
          for (final request in app.http.requestsTo(
            'https://api.twitch.tv/helix/chat/emotes/set',
          ))
            request.uri.queryParametersAll['emote_set_id']!.length,
        ],
        [25, 25, 10],
      );

      // The names of the channels are known by then.
      await connect();
      expect(app.http.requests, hasLength(9));
    });
  });

  testWidgets('an unreadable emote costs none of the sets it came with', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      for (final (set, ids) in [
        ('1', [7, '8']),
        ('2', ['9']),
      ]) {
        app.http.mock.onGet(
          'https://api.twitch.tv/helix/chat/emotes/set',
          queryParameters: {'emote_set_id': set},
          (server) => server.reply(
            200,
            reply([
              for (final id in ids)
                {'id': id, 'name': 'wave$id', 'emote_type': 'globals'},
            ]),
          ),
        );
      }
      final assets = await app.openAssets();
      await tester.pumpThrough(
        assets.userEmotesFuture(
          emoteSets: ['1', '2'],
          headers: const {},
          onError: _noEmotes,
        ),
      );
      expect(assets.userEmoteToObject.keys, ['wave8', 'wave9']);
    });
  });

  for (final (order, first, second) in [('before', 2, 3), ('after', 4, 1)]) {
    testWidgets('a set that fails on a quick reconnect keeps what the first '
        'connection loaded $order it', (tester) async {
      await withApp(tester, (app) async {
        void answer(int status, int seconds) => app.http.mock.onGet(
          'https://api.twitch.tv/helix/chat/emotes/set',
          queryParameters: {'emote_set_id': '1'},
          (server) => server.reply(
            status,
            reply([
              {'id': '1', 'name': 'wave', 'emote_type': 'globals'},
            ]),
            delay: Duration(seconds: seconds),
          ),
        );
        final assets = await app.openAssets();
        void connect() => assets
            .userEmotesFuture(
              emoteSets: ['1'],
              headers: const {},
              onError: _noEmotes,
            )
            .ignore();

        answer(200, first);
        connect();
        await tester.pumpSeconds(1);
        answer(429, second);
        connect();
        await tester.pumpSeconds(5);

        expect(assets.userEmoteToObject.keys, ['wave']);
      });
    });
  }

  testWidgets('an older answer about who shares the chat is ignored', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final birch = _channelIds['Birch']!;
      offer(app.http, {
        'bttv channel': ['birchWave'],
      }, channelId: birch);
      final assets = await app.openAssets();
      void ask() => assets
          .fetchSharedChatAssets(
            channelId: _channelIds['Maple']!,
            headers: const {},
            onEmoteError: _noEmotes,
            onBadgeError: (Object _) => <String, ChatBadge>{},
          )
          .ignore();

      answerSharedChat(app.http, [], seconds: 2);
      ask();
      await tester.pumpSeconds(1);
      answerSharedChat(app.http, [_channelIds['Maple']!, birch], seconds: 3);
      ask();
      await tester.pumpSeconds(2);
      expect(assets.hasLoadedSharedChatAssets, isTrue, reason: 'still asking');
      await tester.pumpSeconds(3);

      expect(assets.emoteToObject.keys, ['birchWave']);
    });
  });

  testWidgets(
    'who shares the chat still counts when asking again fails first',
    (tester) async {
      await withApp(tester, (app) async {
        final birch = _channelIds['Birch']!;
        offer(app.http, {
          'bttv channel': ['birchWave'],
        }, channelId: birch);
        final assets = await app.openAssets();
        void ask() => assets
            .fetchSharedChatAssets(
              channelId: _channelIds['Maple']!,
              headers: const {},
              onEmoteError: _noEmotes,
              onBadgeError: (Object _) => <String, ChatBadge>{},
            )
            .ignore();

        answerSharedChat(app.http, [_channelIds['Maple']!, birch], seconds: 3);
        ask();
        await tester.pumpSeconds(1);
        app.http.mock.onGet(
          sharedChatUrl,
          (server) => server.reply(500, {'message': 'Down'}),
        );
        ask();
        await tester.pumpSeconds(4);

        expect(assets.emoteToObject.keys, ['birchWave']);
      });
    },
  );

  testWidgets('a shared chat that ends before Twitch says who shares it brings '
      'no emotes', (tester) async {
    await withApp(tester, (app) async {
      offer(app.http, {
        'bttv channel': ['birchWave'],
      }, channelId: _channelIds['Birch']!);
      final chat = app.openChat(login: 'maple', name: 'Maple');
      final server = app.sockets.chat;
      await tester.pumpUntil(
        () => server.received.contains('JOIN #maple'),
        waitingFor: 'the app to join',
      );
      await tester.pumpSeconds(1);
      answerSharedChat(app.http, [..._channelIds.values], seconds: 2);

      for (final tags in [
        {'source-room-id': _channelIds['Birch']!},
        const <String, String>{},
      ]) {
        server.send('${chatLine('hi', channel: 'maple', tags: tags)}\r\n');
        await tester.pumpUntilCaughtUp(server.latest);
        await tester.pumpSeconds(0.5);
      }
      await tester.pumpSeconds(4);

      expect(chat.assetsStore.emoteToObject, isEmpty);
    });
  });
}

List<Emote> _noEmotes(Object _) => [];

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

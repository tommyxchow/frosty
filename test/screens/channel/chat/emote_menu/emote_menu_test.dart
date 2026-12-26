import 'dart:convert';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/emotes.dart';
import 'package:frosty/screens/channel/chat/emote_menu/emote_menu_section.dart';
import 'package:frosty/screens/channel/chat/emote_menu/recent_emotes_panel.dart';
import 'package:frosty/utils/twitch_oauth_scopes.dart';
import 'package:frosty/widgets/chat_input/chat_text_field.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat_screen.dart';

/// Emotes from every service, one of each kind.
void _everyKind(TestApp app) => answerEmotes(app, {
  'BTTV global': ['bttvGlobal'],
  'BTTV channel': ['bttvChannel'],
  'BTTV shared': ['bttvShared'],
  'FFZ global': ['ffzGlobal'],
  'FFZ channel': ['ffzChannel'],
  '7TV global': ['sevenGlobal'],
  '7TV channel': ['sevenChannel'],
});

/// What an earlier visit left behind, newest first.
Map<String, Object> _recent(List<Emote> emotes) => {
  'recent_emotes': [for (final emote in emotes) jsonEncode(emote)],
};

Future<void> _toggle(ChatScreen screen) =>
    screen.tap(find.byTooltip('Emote menu'));

Future<void> _openTab(ChatScreen screen, String name) async {
  await screen.tap(find.widgetWithText(Tab, name));
  await screen.settle();
}

List<String> _tabs() => [
  for (final tab in find.byType(Tab).evaluate())
    linesIn(find.byWidget(tab.widget)).single,
];

/// The emotes on the open page of the menu.
List<String> _emotes() => picturesIn(find.byType(EmoteMenuSection));

/// What someone taps to pick the emote called [name].
Finder _tapArea(String name) => find
    .ancestor(of: findPicture(name).last, matching: find.byType(InkWell))
    .first;

void main() {
  runWidgetCases('chat-screen/emote_menu', (tester, c) async {
    await withChat(
      tester,
      settings: c.given['settings'],
      answers: (app) => answerEmotes(app, c.given['emotes']),
      (screen) async {
        expect(screen.input, findsOneWidget);
        if (find.byTooltip('Emote menu').evaluate().isNotEmpty) {
          await _toggle(screen);
        }
        final tabs = _tabs();
        for (final step in c.when) {
          await _openTab(screen, step['open']);
        }
        expect({
          'tabs': tabs,
          if (c.when.isNotEmpty) 'pages': _tabs().skip(tabs.length).toList(),
          if (c.when.isNotEmpty) 'emotes': _emotes(),
        }, c.then);
      },
    );
  });

  testWidgets('opening the menu puts the keyboard away, and it closes again', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await screen.type('hello ');
      await _toggle(screen);
      expect(find.text('Recent'), findsOneWidget);
      expect(screen.isTyping, isFalse);
      expect(screen.typed, 'hello ');

      await _toggle(screen);
      expect(find.text('Recent'), findsNothing);
    });
  });

  testWidgets('a screen reader can say the name of an emote', (tester) async {
    await withChat(tester, answers: _everyKind, (screen) async {
      SemanticsData said() =>
          tester.getSemantics(_tapArea('sevenChannel')).getSemanticsData();

      await _toggle(screen);
      await _openTab(screen, '7TV');
      expect(said().label, 'sevenChannel');
      expect(said().hasAction(SemanticsAction.tap), isTrue);

      // The menu shows what was just picked when it opens again.
      await screen.tap(_tapArea('sevenChannel'));
      await _toggle(screen);
      await _toggle(screen);
      expect(find.byType(RecentEmotesPanel), findsOneWidget);
      expect(said().label, 'sevenChannel');
      expect(said().hasAction(SemanticsAction.tap), isTrue);
    });
  });

  testWidgets('typing closes the menu', (tester) async {
    await withChat(tester, (screen) async {
      await _toggle(screen);
      await screen.tap(screen.input);
      expect(screen.isTyping, isTrue);
      expect(find.text('Recent'), findsNothing);
    });
  });

  testWidgets('the button can be on either side of the text field', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      bool isLeft() =>
          tester.getCenter(find.byTooltip('Emote menu')).dx <
          tester.getCenter(find.byType(ChatTextField)).dx;
      expect(isLeft(), isFalse);
      screen.app.settings.emoteMenuButtonOnLeft = true;
      await screen.settle();
      expect(isLeft(), isTrue);
      await _toggle(screen);
      expect(find.text('Recent'), findsOneWidget);
    });
  });

  testWidgets('a channel without its own emotes has only the global ones', (
    tester,
  ) async {
    await withChat(
      tester,
      answers: (app) => answerEmotes(app, {
        'BTTV global': ['treeWave'],
      }),
      (screen) async {
        await _toggle(screen);
        await _openTab(screen, 'BTTV');
        expect(_tabs().skip(5), ['Global']);
        expect(_emotes(), ['treeWave']);
      },
    );
  });

  testWidgets('tapping emotes writes them, and they become the recent ones', (
    tester,
  ) async {
    await withChat(tester, answers: _everyKind, (screen) async {
      await screen.type('look');
      await _toggle(screen);
      await _openTab(screen, 'BTTV');
      await screen.tapPicture('bttvChannel');
      await screen.tapPicture('bttvShared');
      await screen.tapPicture('bttvChannel');
      expect(screen.typed, 'look bttvChannel bttvShared bttvChannel ');
      expect(find.text('Recent'), findsOneWidget, reason: 'the menu stays');

      await _openTab(screen, 'Recent');
      expect(picturesIn(find.byType(RecentEmotesPanel)), [
        'bttvChannel',
        'bttvShared',
      ]);

      // They are kept for next time.
      final saved = await SharedPreferences.getInstance();
      expect(
        [
          for (final emote in saved.getStringList('recent_emotes')!)
            jsonDecode(emote)['name'],
        ],
        ['bttvChannel', 'bttvShared'],
      );
    });
  });

  testWidgets('holding an emote says what it is and writes nothing', (
    tester,
  ) async {
    await withChat(tester, answers: _everyKind, (screen) async {
      await _toggle(screen);
      await _openTab(screen, 'FFZ');
      await tester.longPress(findPicture('ffzChannel'), warnIfMissed: false);
      await screen.settle();
      expect(find.text('FrankerFaceZ channel emote'), findsOneWidget);
      expect(find.text('by Juniper'), findsOneWidget);
      expect(screen.typed, isEmpty);
      expect(screen.app.phone.system.haptics, contains('lightImpact'));
    });
  });

  for (final (where, size, settings) in [
    ('upright', phonePortrait, <String, Object>{}),
    ('sideways beside the video', phoneLandscape, {'chatWidth': 0.4}),
  ]) {
    testWidgets('$where, the last emotes are clear of the navigation bar', (
      tester,
    ) async {
      final names = [for (var i = 100; i < 300; i++) 'emote$i'];
      tester.showNavigationBar();
      await withChat(
        tester,
        size: size,
        settings: settings,
        preferences: _recent([
          for (final name in names.take(48)) emote(name: name),
        ]),
        answers: (app) => answerEmotes(app, {'7TV channel': names}),
        (screen) async {
          await _toggle(screen);
          await tester.expectLastClearOfNavigationBar(
            _tapArea(names[47]),
            list: find.byType(RecentEmotesPanel),
          );
          await _openTab(screen, '7TV');
          await tester.expectLastClearOfNavigationBar(
            _tapArea(names.last),
            list: find.byType(EmoteMenuSection),
          );
        },
      );
    });
  }

  group('recent emotes', () {
    testWidgets('stay where they are until the menu opens again', (
      tester,
    ) async {
      List<String> recent() => picturesIn(find.byType(RecentEmotesPanel));
      await withChat(
        tester,
        preferences: _recent([
          emote(name: 'sevenGlobal', type: EmoteType.sevenTVGlobal),
          emote(name: 'ffzGlobal', type: EmoteType.ffzGlobal),
          emote(name: 'bttvGlobal', type: EmoteType.bttvGlobal),
        ]),
        answers: _everyKind,
        (screen) async {
          const before = ['sevenGlobal', 'ffzGlobal', 'bttvGlobal'];
          await _toggle(screen);
          expect(recent(), before);

          // Two taps on one spot write the same emote twice.
          final spot = tester.getCenter(findPicture('bttvGlobal').last);
          for (var i = 0; i < 2; i++) {
            await tester.tapAt(spot);
            await screen.settle();
          }
          expect(screen.typed, 'bttvGlobal bttvGlobal ');
          expect(recent(), before);

          await _openTab(screen, 'BTTV');
          await screen.tapPicture('bttvChannel');
          await _openTab(screen, 'Recent');
          expect(recent(), before, reason: 'the menu never closed');

          await _toggle(screen);
          await _toggle(screen);
          expect(recent(), [
            'bttvChannel',
            'bttvGlobal',
            'sevenGlobal',
            'ffzGlobal',
          ]);
        },
      );
    });

    testWidgets('clearing them empties the list at once, and it fills again', (
      tester,
    ) async {
      await withChat(
        tester,
        preferences: _recent([
          emote(name: 'sevenGlobal', type: EmoteType.sevenTVGlobal),
          emote(name: 'ffzGlobal', type: EmoteType.ffzGlobal),
        ]),
        answers: _everyKind,
        (screen) async {
          await _toggle(screen);
          await screen.tap(find.byTooltip('Clear recent emotes'));
          expect(find.text('No recent emotes'), findsOneWidget);

          await _openTab(screen, 'BTTV');
          await screen.tapPicture('bttvChannel');
          await _openTab(screen, 'Recent');
          expect(picturesIn(find.byType(RecentEmotesPanel)), ['bttvChannel']);
        },
      );
    });

    testWidgets('nothing was used yet', (tester) async {
      await withChat(tester, (screen) async {
        await _toggle(screen);
        expect(find.text('No recent emotes'), findsOneWidget);
        expect(find.byTooltip('Clear recent emotes'), findsNothing);
      });
    });

    testWidgets('those from last time are kept, and can be cleared', (
      tester,
    ) async {
      await withChat(
        tester,
        preferences: _recent([
          emote(name: 'bttvChannel', type: EmoteType.bttvChannel),
        ]),
        answers: _everyKind,
        (screen) async {
          await _toggle(screen);
          await screen.tapPicture('bttvChannel');
          expect(screen.typed, 'bttvChannel ');

          await _openTab(screen, 'BTTV');
          expect(
            find.byTooltip('Clear recent emotes'),
            findsNothing,
            reason: 'only on the first page',
          );
          await _openTab(screen, 'Recent');
          await screen.tap(find.byTooltip('Clear recent emotes'));
          expect(find.text('No recent emotes'), findsOneWidget);
          expect(find.byTooltip('Clear recent emotes'), findsNothing);
          expect(screen.notification, 'Recent emotes cleared');
        },
      );
    });

    testWidgets('one that is not in this chat is shown but not written', (
      tester,
    ) async {
      await withChat(
        tester,
        preferences: _recent([
          emote(name: 'elsewhere', type: EmoteType.bttvChannel),
          // The same name from another service is another emote.
          emote(name: 'bttvChannel', type: EmoteType.ffzChannel),
        ]),
        answers: _everyKind,
        (screen) async {
          await _toggle(screen);
          await screen.tapPicture('elsewhere');
          await tester.tapAt(tester.getCenter(findPicture('bttvChannel').last));
          await screen.settle();
          expect(screen.typed, isEmpty);

          await tester.longPress(findPicture('elsewhere'), warnIfMissed: false);
          await screen.settle();
          expect(find.text('BetterTTV channel emote'), findsOneWidget);
        },
      );
    });
  });

  group('Twitch emotes', () {
    /// Opens the Twitch page as someone with emotes from [sets].
    Future<void> openTwitch(
      ChatScreen screen, {
      Map<String, List<Json>> sets = const {},
      bool subscriber = false,
    }) async {
      answerEmoteSets(screen.app.http, sets);
      await screen.receive([
        if (sets.isNotEmpty) globalUserState(sets.keys),
        userState(subscriber: subscriber),
      ]);
      await screen.settle();
      await _toggle(screen);
      await _openTab(screen, 'Twitch');
    }

    void channelEmote(TestApp app) => answerEmotes(app, {
      'Twitch channel': [
        {'name': 'mapleHi', 'type': 'subscriptions', 'owner': '2002'},
      ],
    });

    testWidgets("each channel's emotes have their own page", (tester) async {
      await withChat(tester, answers: channelEmote, (screen) async {
        screen.knows(userJson(id: '1002', name: 'Fern'));
        await openTwitch(
          screen,
          sets: {
            'global': [
              {'name': 'smile', 'type': 'globals', 'owner': '0'},
            ],
            'fern': [
              {'name': 'fernHi', 'type': 'subscriptions', 'owner': '1002'},
            ],
            'turbo': [
              {'name': 'monkey', 'type': 'subscriptions', 'owner': 'twitch'},
            ],
            'unlocked': [
              {'name': 'medal', 'type': 'hypetrain', 'owner': '0'},
            ],
          },
        );
        expect(_tabs().skip(5).toSet(), {
          'Channel',
          'Global',
          'Fern',
          'Unlocked',
        });
        await _openTab(screen, 'Global');
        expect(_emotes(), ['smile', 'monkey']);
        await _openTab(screen, 'Fern');
        expect(_emotes(), ['fernHi']);
        await screen.tapPicture('fernHi');
        expect(screen.typed, 'fernHi ');
        await _openTab(screen, 'Unlocked');
        expect(_emotes(), ['medal']);
      });
    });

    testWidgets('a subscriber can use the emotes of the channel', (
      tester,
    ) async {
      await withChat(tester, answers: channelEmote, (screen) async {
        await openTwitch(screen, subscriber: true);
        await screen.tapPicture('mapleHi');
        expect(screen.typed, 'mapleHi ');
      });
    });

    testWidgets('someone who does not subscribe can only look at them', (
      tester,
    ) async {
      await withChat(tester, answers: channelEmote, (screen) async {
        await openTwitch(screen);
        await screen.tapPicture('mapleHi');
        expect(screen.typed, isEmpty);
        await tester.longPress(findPicture('mapleHi'), warnIfMissed: false);
        await screen.settle();
        expect(find.text('Copy name'), findsOneWidget);
      });
    });

    testWidgets("the channel's own page is not there twice", (tester) async {
      await withChat(tester, answers: channelEmote, (screen) async {
        screen.knows(userJson(id: '2002', name: 'MapleTree'));
        await openTwitch(
          screen,
          subscriber: true,
          sets: {
            'maple': [
              {'name': 'mapleHi', 'type': 'subscriptions', 'owner': '2002'},
            ],
          },
        );
        expect(_tabs().skip(5), ['Channel']);
      });
    });

    testWidgets('emotes of a channel with "Channel" in its name can be used', (
      tester,
    ) async {
      await withChat(tester, (screen) async {
        screen.knows(userJson(id: '1003', name: 'TreeChannel'));
        await openTwitch(
          screen,
          sets: {
            'tree': [
              {'name': 'treeHi', 'type': 'subscriptions', 'owner': '1003'},
            ],
          },
        );
        await _openTab(screen, 'TreeChannel');
        await screen.tapPicture('treeHi');
        expect(screen.typed, 'treeHi ');
      });
    });

    const hyped = {'name': 'hyped', 'type': 'hypetrain', 'owner': '1001'};
    const mapleFollow = {
      'name': 'mapleFollow',
      'type': 'follower',
      'owner': '2002',
    };
    const offer = 'Log in again to see all your emotes.';

    /// MapleTree's own emotes, and what Willow has: one from a hype train, and
    /// one for following MapleTree.
    void everyEmote(TestApp app) {
      answerEmotes(app, {
        'Twitch channel': [
          {'name': 'mapleHi', 'type': 'subscriptions', 'owner': '2002'},
          mapleFollow,
        ],
      });
      answerUserEmotes(
        app.http,
        pages: [
          [],
          [hyped],
        ],
        following: {
          '2002': [mapleFollow, hyped],
          '1002': [
            {'name': 'fernFollow', 'type': 'follower', 'owner': '1002'},
          ],
        },
      );
    }

    /// What the app asked about the person's own emotes: a channel's id for
    /// those of following it, and `all` for the start of the whole list.
    List<String> askedFor(TestApp app) => [
      for (final request in app.http.requestsTo(userEmotesUrl))
        if (request.queryParameters['after'] == null)
          request.queryParameters['broadcaster_id'] ?? 'all',
    ];

    testWidgets('following a channel and hype trains give emotes to use, and '
        'the ones to use come first', (tester) async {
      await withChat(tester, answers: everyEmote, (screen) async {
        await openTwitch(screen, sets: const {'global': []});
        expect(find.text(offer), findsNothing);
        expect(_tabs().skip(5), ['Channel', 'Unlocked']);
        expect(_emotes(), ['mapleFollow', 'mapleHi']);

        await screen.tapPicture('mapleHi');
        expect(screen.typed, isEmpty);
        await screen.tapPicture('mapleFollow');
        expect(screen.typed, 'mapleFollow ');
        await _openTab(screen, 'Unlocked');
        await screen.tapPicture('hyped');
        expect(screen.typed, 'mapleFollow hyped ');
      });
    });

    testWidgets('they are suggested while typing', (tester) async {
      await withChat(tester, answers: everyEmote, (screen) async {
        await screen.receive([
          globalUserState(['global']),
          userState(),
        ]);
        await screen.settle();
        List<String> suggested() => [
          for (final emote in screen.chat.matchingEmotes) emote.name,
        ];
        await screen.type('maple');
        expect(suggested(), ['mapleFollow']);
        await screen.type('hyp');
        expect(suggested(), ['hyped']);
      });
    });

    testWidgets('all chats share the list of everything, and each asks for its '
        'own channel', (tester) async {
      await withChat(tester, answers: everyEmote, (screen) async {
        final state = globalUserState(['global']);
        await screen.receive([state, userState()]);
        final fern = await screen.addChat();
        await screen.receive([state], from: fern);
        expect(askedFor(screen.app), ['2002', 'all', '1002']);

        List<String> mine(int tab) => [
          ...screen
              .tabs
              .tabs[tab]
              .chatStore!
              .assetsStore
              .userEmoteToObject
              .keys,
        ];
        expect(mine(0), ['mapleFollow', 'hyped']);
        expect(mine(1), ['fernFollow', 'hyped']);
      });
    });

    testWidgets('connecting again asks for everything once an hour, and '
        'refreshing does at once', (tester) async {
      await withChat(tester, answers: everyEmote, (screen) async {
        final state = globalUserState(['global']);
        await screen.receive([state]);
        screen.app.http.requests.clear();

        await screen.receive([state]);
        expect(askedFor(screen.app), ['2002']);
        await screen.app.passTime(const Duration(hours: 1));
        await screen.receive([state]);
        expect(askedFor(screen.app), ['2002', '2002', 'all']);

        screen.app.http.requests.clear();
        await screen.tap(find.byTooltip('More'));
        await screen.tap(find.text('Refresh emotes and badges'));
        await tester.pump(const Duration(seconds: 3));
        expect(askedFor(screen.app), ['2002', 'all']);
      });
    });

    const rowanHi = {
      'name': 'rowanHi',
      'type': 'subscriptions',
      'owner': '1001',
    };
    const rowanFollow = {
      'name': 'rowanFollow',
      'type': 'follower',
      'owner': '1001',
    };

    /// The emotes of everything, with a subscription to Rowan.
    void withRowan(TestApp app, {List<Object> down = const []}) =>
        answerUserEmotes(
          app.http,
          pages: [
            [rowanHi],
            [hyped],
          ],
          following: {
            '2002': [mapleFollow],
            '1001': [rowanFollow],
          },
          down: down,
        );

    testWidgets('a refresh that fails halfway keeps every emote', (
      tester,
    ) async {
      await withChat(tester, answers: withRowan, (screen) async {
        List<String> mine() => [
          ...screen.chat.assetsStore.userEmoteToObject.keys,
        ];
        await screen.receive([
          globalUserState(['global']),
        ]);
        await screen.settle();
        const all = ['mapleFollow', 'rowanHi', 'hyped', 'rowanFollow'];
        expect(mine(), all);

        for (final down in [
          [1],
          [2],
          ['1001'],
          ['2002'],
        ]) {
          withRowan(screen.app, down: down);
          screen.chat.refreshAssets().ignore();
          for (var i = 0; i < 100; i++) {
            await tester.pump(const Duration(milliseconds: 100));
            expect(mine(), all, reason: 'with $down down');
          }
        }
      });
    });

    testWidgets(
      "a channel's emotes that failed are asked for by the next chat",
      (tester) async {
        await withChat(
          tester,
          answers: (app) => withRowan(app, down: ['1001']),
          (screen) async {
            final mine = screen.chat.assetsStore;
            final state = globalUserState(['global']);
            await screen.receive([state]);
            await screen.settle();
            expect(mine.userEmoteToObject.keys, isNot(contains('rowanFollow')));

            withRowan(screen.app);
            await screen.receive([state], from: await screen.addChat());
            await tester.pump(const Duration(seconds: 3));
            await screen.settle();
            expect(mine.userEmoteToObject.keys, contains('rowanFollow'));
          },
        );
      },
    );

    testWidgets(
      'a refresh in one chat brings the names of new channels to all',
      (tester) async {
        await withChat(tester, answers: everyEmote, (screen) async {
          final state = globalUserState(['global']);
          await screen.receive([state]);
          await screen.receive([state], from: await screen.addChat());
          withRowan(screen.app);
          answerOwnedEmoteSets(screen.app.http, const {}, {'1001': 'Rowan'});
          screen.tabs.tabs[1].chatStore!.refreshAssets().ignore();
          await tester.pump(const Duration(seconds: 3));
          await screen.settle();
          for (final tab in screen.tabs.tabs) {
            expect(
              tab.chatStore!.assetsStore.userEmoteSectionToEmotes.keys,
              contains('Rowan'),
            );
          }
        });
      },
    );

    testWidgets('a refresh while the list loads stops the earlier one', (
      tester,
    ) async {
      await withChat(tester, answers: everyEmote, (screen) async {
        final app = screen.app;
        screen.server.send('${globalUserState(['global'])}\r\n');
        await tester.pumpUntil(
          () => askedFor(app).length == 2,
          waitingFor: 'the first page',
        );
        screen.chat.refreshAssets().ignore();
        await tester.pump(const Duration(seconds: 3));
        await screen.settle();
        expect(
          app.http
              .requestsTo(userEmotesUrl)
              .where((it) => it.queryParameters['after'] == 'page-1'),
          hasLength(1),
        );
        expect(
          screen.chat.assetsStore.userEmoteToObject.keys,
          contains('hyped'),
        );
      });
    });

    testWidgets('signing out leaves no emotes', (tester) async {
      await withChat(tester, answers: withRowan, (screen) async {
        await screen.receive([
          globalUserState(['global']),
        ]);
        await screen.settle();
        final mine = screen.chat.assetsStore;
        expect(mine.userEmoteToObject, isNotEmpty);
        await tester.pumpThrough(screen.app.auth.logout());
        await screen.settle();
        expect(mine.userEmoteToObject, isEmpty);
      });
    });

    testWidgets('signing out while the list loads stops it, and no emotes are '
        'left', (tester) async {
      await withChat(tester, answers: everyEmote, (screen) async {
        final app = screen.app;
        final mine = screen.chat.assetsStore;
        screen.server.send('${globalUserState(['global'])}\r\n');
        await tester.pumpUntil(
          () => askedFor(app).length == 2,
          waitingFor: 'the first page',
        );
        await tester.pumpThrough(app.auth.logout());
        await screen.settle();
        expect(app.http.requestsTo(userEmotesUrl), hasLength(2));
        expect(mine.userEmoteToObject, isEmpty);
      });
    });

    testWidgets("with Twitch's emotes off nothing is asked for until they are "
        'on', (tester) async {
      await withChat(
        tester,
        settings: {'showTwitchEmotes': false},
        answers: everyEmote,
        (screen) async {
          await screen.receive([
            globalUserState(['global']),
          ]);
          expect(askedFor(screen.app), isEmpty);
          screen.app.settings.showTwitchEmotes = true;
          await screen.settle();
          expect(askedFor(screen.app), ['2002', 'all']);
        },
      );
    });

    testWidgets('an old sign-in keeps its emotes, and one line says how to get '
        'the rest', (tester) async {
      await withChat(tester, oldSignIn: true, answers: everyEmote, (
        screen,
      ) async {
        final app = screen.app;
        await openTwitch(
          screen,
          sets: {
            'global': [
              {'name': 'smile', 'type': 'globals', 'owner': '0'},
            ],
          },
        );
        expect(askedFor(app), isEmpty);
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text(offer), findsOneWidget);
        expect(_tabs().skip(5), ['Channel', 'Global']);
        await _openTab(screen, 'Global');
        await screen.tapPicture('smile');
        expect(screen.typed, 'smile ');

        // The line is only where the emotes would be.
        await _openTab(screen, 'BTTV');
        expect(find.text(offer), findsNothing);

        // Going to Twitch's page and back changes nothing.
        await _openTab(screen, 'Twitch');
        await screen.tap(find.text('Log in'));
        expect(find.text('Log in again'), findsOneWidget);
        await tester.pageBack();
        await screen.settle();
        expect(app.auth.isLoggedIn, isTrue);
        expect(find.text(offer), findsOneWidget);

        await screen.tap(find.byTooltip("Don't show this again"));
        expect(find.text(offer), findsNothing);
        await _toggle(screen);
        await _toggle(screen);
        await _openTab(screen, 'Twitch');
        expect(find.text(offer), findsNothing);
      });
    });

    for (final textScale in [1.0, 2.0]) {
      testWidgets(
        'on a small phone on its side, that line leaves the emotes in '
        'reach, with text ${textScale}x as large',
        (tester) async {
          await withChat(
            tester,
            size: const Size(568, 320),
            settings: {'chatWidth': 0.4},
            oldSignIn: true,
            answers: (app) => answerEmotes(app, {
              'Twitch channel': [
                for (var i = 0; i < 60; i++)
                  {'name': 'maple$i', 'type': 'subscriptions', 'owner': '2002'},
              ],
            }),
            (screen) async {
              tester.platformDispatcher.textScaleFactorTestValue = textScale;
              await openTwitch(screen, subscriber: true);
              final all = find
                  .descendant(
                    of: find.byType(EmoteMenuSection),
                    matching: find.byType(Scrollable),
                  )
                  .first;
              await tester.drag(all, const Offset(0, -120));
              await screen.settle();
              expect(find.text(offer).hitTestable(), findsNothing);
              await screen.tap(
                find
                    .descendant(of: all, matching: find.byType(InkWell))
                    .hitTestable()
                    .first,
              );
              expect(screen.typed, startsWith('maple'));
            },
          );
        },
      );
    }

    testWidgets('logging in from that line brings the emotes, and chat stays '
        'connected', (tester) async {
      await withChat(tester, oldSignIn: true, answers: everyEmote, (
        screen,
      ) async {
        final app = screen.app;
        await openTwitch(screen);
        await screen.tap(find.text('Log in'));
        app.http.mock.onGet(
          'https://id.twitch.tv/oauth2/validate',
          (server) => server.reply(200, {
            'user_id': '9001',
            'scopes': twitchSignInScopes(),
          }),
        );
        await app.phone.webViews.latest.navigate(
          'https://twitch.tv/login#access_token=FAKE-NEW-TOKEN',
        );
        await screen.settle();
        await screen.settle();

        expect(find.text('Log in again'), findsNothing);
        expect(app.auth.token, 'FAKE-NEW-TOKEN');
        expect(find.text(offer), findsNothing);
        await _openTab(screen, 'Unlocked');
        await screen.tapPicture('hyped');
        expect(screen.typed, 'hyped ');
        expect(app.sockets.chat.connections, hasLength(1));
        expect(screen.server.isOpen, isTrue);
      });
    });

    testWidgets("a guest's emotes are not asked for", (tester) async {
      await withChat(tester, signedIn: false, answers: everyEmote, (
        screen,
      ) async {
        await screen.tap(find.byTooltip('More'));
        await screen.tap(find.text('Refresh emotes and badges'));
        await tester.pump(const Duration(seconds: 3));
        expect(askedFor(screen.app), isEmpty);
      });
    });

    testWidgets("refreshing shows the channel's emotes once", (tester) async {
      await withChat(tester, answers: channelEmote, (screen) async {
        await screen.tap(find.byTooltip('More'));
        await screen.tap(find.text('Refresh emotes and badges'));
        await tester.pump(const Duration(seconds: 3));
        await screen.tapAway();
        await openTwitch(screen);
        expect(_emotes(), ['mapleHi']);
      });
    });
  });

  for (final (where, size, settings, across) in [
    ('upright', phonePortrait, <String, Object>{}, 8),
    ('sideways beside the video', phoneLandscape, {'chatWidth': 0.4}, 6),
    ('sideways without the video', phoneLandscape, {'showVideo': false}, 16),
  ]) {
    testWidgets('$where, $across emotes fit side by side', (tester) async {
      await withChat(
        tester,
        size: size,
        settings: settings,
        answers: (app) => answerEmotes(app, {
          '7TV channel': [for (var i = 10; i < 30; i++) 'emote$i'],
        }),
        (screen) async {
          await _toggle(screen);
          await _openTab(screen, '7TV');
          final heights = [
            for (final name in _emotes())
              tester.getCenter(findPicture(name)).dy,
          ];
          expect(
            heights.where((height) => height == heights.first).length,
            across,
          );
        },
      );
    });
  }

  group('in the text field', () {
    testWidgets('a whole emote name is drawn as its picture', (tester) async {
      await withChat(tester, answers: _everyKind, (screen) async {
        List<String> pictures() => picturesIn(find.byType(ChatTextField));
        await screen.type('bttvGloba');
        expect(pictures(), isEmpty);
        await screen.type('hi bttvGlobal  sevenChannel bttvglobal');
        expect(pictures(), ['bttvGlobal', 'sevenChannel']);

        // What is sent is what was typed, spaces included.
        await screen.tap(find.byTooltip('Send'));
        await tester.pumpUntilCaughtUp(screen.server);
        expect(
          screen.server.received,
          contains(
            'PRIVMSG #mapletree :hi bttvGlobal  sevenChannel bttvglobal',
          ),
        );
      });
    });

    testWidgets('one backspace takes a whole emote away', (tester) async {
      await withChat(tester, answers: _everyKind, (screen) async {
        await screen.type('hi bttvGlobal');
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'hi bttvGloba',
            selection: TextSelection.collapsed(offset: 12),
          ),
        );
        await screen.settle();
        expect(screen.typed, 'hi ');
      });
    });

    testWidgets("one's own Twitch emotes are drawn too", (tester) async {
      await withChat(tester, (screen) async {
        answerEmoteSets(screen.app.http, {
          'global': [
            {'name': 'smile', 'type': 'globals', 'owner': '0'},
          ],
        });
        await screen.receive([
          globalUserState(['global']),
          userState(),
        ]);
        await screen.type('smile');
        expect(picturesIn(find.byType(ChatTextField)), ['smile']);
      });
    });
  });
}

import 'dart:convert';

import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/irc.dart';
import 'package:frosty/screens/channel/chat/stores/chat_store.dart';
import 'package:frosty/screens/channel/chat/stores/chat_tabs_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobx/mobx.dart';

import '../../../support/cases.dart';
import '../../../support/fake_emotes.dart';
import '../../../support/fake_sockets.dart';
import '../../../support/records.dart';
import '../../../support/test_app.dart';

/// Made-up channels. A login is the name in lowercase, and an id its place in
/// this list after 2000.
const _channels = [
  ...['Maple', 'Birch', 'Cedar', 'Aspen', 'Elm', 'Fir', 'Hazel', 'Larch'],
  ...['Oak', 'Pine', 'Willow'],
];

String _idOf(String channel) => '${2000 + _channels.indexOf(channel)}';

/// Later than any clock that runs this, since a chat's own "Connecting" line
/// has the real time and has to come before every message.
final _firstMessage = DateTime.utc(2100).millisecondsSinceEpoch;

void main() {
  runWidgetCases('chat-tabs/tabs', (tester, c) async {
    final given = c.given;
    final saved = {
      'persistChatTabs': given['remember'] ?? true,
      'secondaryTabs': [
        for (final channel in given['saved'])
          {
            'channelId': _idOf(channel),
            'channelLogin': channel.toLowerCase(),
            'displayName': channel,
          },
      ],
    };
    await withApp(tester, settings: saved, (app) async {
      final tabs = _Tabs(app, given['channel']);
      final store = tabs.store;
      late (String, String) onScreen;
      app.watch(
        () => onScreen = (
          tabs.names.join(' '),
          store.activeChatStore.displayName,
        ),
      );
      await tabs.playAll(c.when);

      expect({
        'tabs': tabs.names,
        'active': store.activeTab.displayName,
        'connected': tabs.connected,
        'saved': [
          for (final tab in app.settings.secondaryTabs) tab.displayName,
        ],
        'refused': tabs.refused,
      }, c.then);
      expect(onScreen, (
        tabs.names.join(' '),
        store.activeTab.displayName,
      ), reason: 'what the screen was told');
      expect(
        [for (final chat in app.sockets.chat.connections) ?_joined(chat)]
          ..sort(),
        [for (final name in tabs.connected) name.toLowerCase()]..sort(),
        reason: 'channels the chat server still has this app in',
      );
    });
  });

  runWidgetCases('chat-tabs/unread', (tester, c) async {
    await withApp(tester, (app) async {
      final tabs = await _Tabs.open(app, c.given['chats']);
      late List<String> onScreen;
      app.watch(
        () => onScreen = [
          for (final (index, name) in tabs.names.indexed)
            if (tabs.store.hasUnreadMessages(index)) name,
        ],
      );
      await tabs.playAll(c.when);

      expect(onScreen, c.then['unread']);
    });
  });

  runWidgetCases('chat-tabs/merged', (tester, c) async {
    await withApp(tester, (app) async {
      final tabs = await _Tabs.open(app, c.given['chats']);
      final store = tabs.store;
      late Map<String, Object> onScreen;
      app.watch(
        () => onScreen = {
          'merged': store.mergedMode,
          'shown': [
            for (final MergedMessage(:ircMessage, :chatStore)
                in store.mergedMessages)
              // The app writes some lines itself, and those have no raw text.
              if (ircMessage.raw.isNotEmpty)
                '${chatStore.displayName}: ${ircMessage.message}',
          ],
          'following': store.mergedAutoScroll,
          'new': store.mergedBufferCount,
        },
      );
      await tabs.playAll(c.when);

      expect(onScreen, c.then);
    });
  });

  runWidgetCases('chat-tabs/merged-pictures', (tester, c) async {
    await withApp(tester, (app) async {
      final tabs = await _Tabs.open(app, c.given['chats']);
      tabs.answerUsers(c.given['known']);
      for (final step in c.when) {
        await tabs.play(step);
        // Long enough for every answer, and for a request it leads to.
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      expect(
        [
          for (final request in app.http.requestsTo(_usersUrl))
            _channels.singleWhere(
              (channel) => _idOf(channel) == request.queryParameters['id'],
            ),
        ],
        c.then['asked'],
        reason: 'asked',
      );
      expect(
        [
          for (final MapEntry(key: id, value: user)
              in tabs.store.mergedChannelIdToUserTwitch.entries)
            if (user.id == id) user.displayName,
        ],
        unorderedEquals(c.then['pictures']),
        reason: 'pictures',
      );
    });
  });

  runWidgetCases('chat-tabs/input', (tester, c) async {
    await withApp(tester, (app) async {
      await app.signIn();
      final tabs = await _Tabs.open(app, c.given['chats']);
      Map<String, ChatStore> chats() => {
        for (final tab in tabs.store.tabs) tab.displayName: ?tab.chatStore,
      };
      // As on the chat screen: a text box per chat, or one while merged.
      await app.show(
        Scaffold(
          body: Observer(
            builder: (_) => Column(
              children: [
                for (final chat
                    in tabs.store.mergedMode
                        ? [tabs.store.activeChatStore]
                        : chats().values)
                  TextField(
                    controller: chat.textController,
                    focusNode: chat.textFieldFocusNode,
                  ),
              ],
            ),
          ),
        ),
      );
      await tabs.playAll(c.when);
      await tester.pump();

      List<String> where(bool Function(ChatStore chat) test) => [
        for (final MapEntry(key: name, value: chat) in chats().entries)
          if (test(chat)) name,
      ];
      expect({
        'active': tabs.store.activeTab.displayName,
        'drafts': chats().map(
          (name, chat) => MapEntry(name, chat.textController.text),
        ),
        'answering': where((chat) => chat.replyingToMessage != null),
        'keyboard': where((chat) => chat.textFieldFocusNode.hasFocus),
        'emoteMenu': where((chat) => chat.assetsStore.showEmoteMenu),
        'sent': [
          for (final line in app.sockets.chat.received)
            if (line.contains('PRIVMSG')) line,
        ],
        'notice': ?tabs.store.activeChatStore.notification,
      }, c.then);
    });
  });

  testWidgets('a chat is recognised by its id after the channel is renamed', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final tabs = await _Tabs.open(app, ['Maple', 'Birch']);

      final added = tabs.store.addTab(
        channelId: _idOf('Birch'),
        channelLogin: 'silverbirch',
        displayName: 'SilverBirch',
      );

      expect(added, isFalse);
      expect(tabs.names, ['Maple', 'Birch']);
      expect(tabs.store.activeTab.displayName, 'Birch');
    });
  });

  testWidgets('extra chats are saved with what is needed to join them', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await _Tabs.open(app, ['Maple', 'Birch']);

      // An update has to read what the version before it saved.
      expect(jsonDecode(jsonEncode(app.settings))['secondaryTabs'], [
        {
          'channelId': _idOf('Birch'),
          'channelLogin': 'birch',
          'displayName': 'Birch',
        },
      ]);
    });
  });

  testWidgets('the tab bar shows from two chats, and ten is the most', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final tabs = _Tabs(app, 'Maple');
      final seen = <(bool, bool)>[];
      void look() => seen.add((tabs.store.showTabBar, tabs.store.canAddTab));

      look();
      for (final channel in _channels.skip(1).take(9)) {
        await tabs.play({'do': 'open', 'chat': channel});
        look();
      }

      expect(seen, [
        (false, true),
        for (var chats = 2; chats < 10; chats++) (true, true),
        (true, false),
      ]);
    });
  });

  testWidgets("disconnecting a chat that isn't shown tells the screen", (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final tabs = await _Tabs.open(app, ['Maple', 'Birch']);
      late List<String> onScreen;
      app.watch(() => onScreen = tabs.connected);

      await tabs.play({'do': 'disconnect', 'chat': 'Birch'});

      expect(onScreen, ['Maple']);
    });
  });

  testWidgets('a busy chat in the background redraws its tab only once', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final tabs = await _Tabs.open(app, ['Maple', 'Birch']);
      final drawn = <bool>[];
      app.watch(() => drawn.add(tabs.store.hasUnreadMessages(1)));

      for (var second = 1; second <= 3; second++) {
        await tabs.play({
          'do': 'message',
          'chat': 'Birch',
          'text': '$second',
          'at': second,
        });
        await tabs.play({'do': 'wait', 'seconds': 0.2});
      }

      expect(drawn, [false, true]);
    });
  });

  testWidgets('a place in the tab bar that is not there changes nothing', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final tabs = await _Tabs.open(app, ['Maple', 'Birch']);
      final store = tabs.store;

      for (final index in [-1, 2]) {
        store
          ..setActiveTab(index)
          ..activateTab(index)
          ..deactivateTab(index);
        expect(store.removeTab(index), isFalse);
        expect(store.hasUnreadMessages(index), isFalse);
      }

      expect(tabs.names, ['Maple', 'Birch']);
      expect(tabs.connected, ['Maple', 'Birch']);
      expect(store.activeTab.displayName, 'Maple');
    });
  });

  testWidgets('signed out every chat joins as a guest, and signing in rejoins '
      'them all as the user', (tester) async {
    await withApp(tester, (app) async {
      final tabs = await _Tabs.open(app, ['Maple', 'Birch']);
      final server = app.sockets.chat;
      List<String> logins() => [
        for (final line in server.received)
          if (line.startsWith('NICK ')) line,
      ];
      expect(logins(), ['NICK justinfan888', 'NICK justinfan888']);

      await app.signIn();
      await tester.pumpUntil(
        () => logins().length == 4,
        waitingFor: 'both chats to come back',
      );
      await tabs.settle();

      expect(logins().skip(2), ['NICK willow', 'NICK willow']);
      expect(tabs.connected, ['Maple', 'Birch']);
    });
  });

  testWidgets(
    "signing out removes the user's own emotes from every open chat",
    (tester) async {
      await withApp(tester, (app) async {
        await app.signIn();
        answerOwnedEmoteSets(
          app.http,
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
        final tabs = await _Tabs.open(app, ['Maple', 'Birch']);
        Future<void> listEmotes(String channel) async {
          final chat = tabs._connectionOf(channel);
          chat.send('@emote-sets=11 :tmi.twitch.tv GLOBALUSERSTATE\r\n');
          await tester.pumpUntilCaughtUp(chat);
        }

        late List<Map<String, String>> onScreen;
        app.watch(
          () => onScreen = [
            for (final tab in tabs.store.tabs)
              sources(tab.chatStore!.assetsStore.userEmoteToObject),
          ],
        );
        await listEmotes('Maple');
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
        expect(onScreen, [
          {'rowanHi': 'twitch sub'},
          <String, String>{},
        ]);

        // Birch's are still on their way when the user signs out.
        const late = Duration(seconds: 5);
        app.http.mock.onGet(
          'https://api.twitch.tv/helix/chat/emotes/set',
          queryParameters: {'emote_set_id': '11'},
          (server) => server.reply(
            200,
            reply([
              {'id': 'rowanHi', 'name': 'rowanHi', 'emote_type': 'globals'},
            ]),
            delay: late,
          ),
        );
        await listEmotes('Birch');
        await tester.pumpThrough(app.auth.logout());
        await tabs.settle();
        await tester.pump(late);
        await tester.pump();

        expect(app.auth.isLoggedIn, isFalse);
        expect(onScreen, [<String, String>{}, <String, String>{}]);
      });
    },
  );

  testWidgets("signing in as someone else removes the user's own emotes too", (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await app.signIn();
      answerOwnedEmoteSets(
        app.http,
        {
          '11': {
            'type': 'globals',
            'owner': '1001',
            'emotes': ['rowanHi'],
          },
        },
        {},
      );
      final tabs = await _Tabs.open(app, ['Maple']);
      final chat = tabs._connectionOf('Maple')
        ..send('@emote-sets=11 :tmi.twitch.tv GLOBALUSERSTATE\r\n');
      await tester.pumpUntilCaughtUp(chat);
      await tester.pump(const Duration(milliseconds: 100));
      final assets = tabs.store.activeChatStore.assetsStore;
      expect(assets.userEmoteToObject.keys, ['rowanHi']);

      await app.signIn(user: userJson(id: '9002', name: 'Hazel'));
      await tabs.settle();
      expect(assets.userEmoteToObject, isEmpty);
    });
  });

  testWidgets('the screen stays awake until the channel is left', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final tabs = await _Tabs.open(app, ['Maple', 'Birch'], close: false);
      final wakelock = app.phone.wakelock;
      expect(wakelock.isOn, isTrue);

      await tabs.play({'do': 'close', 'chat': 'Birch'});
      expect(wakelock.isOn, isTrue);

      tabs.store.dispose();
      await tester.pump();
      expect(wakelock.isOn, isFalse);
    });
  });

  testWidgets('the screen stays awake when a second channel closes', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      // One opened from a link is on top of the one before it.
      final below = _Tabs(app, 'Maple', close: false);
      final above = _Tabs(app, 'Birch', close: false);
      final wakelock = app.phone.wakelock;

      above.store.dispose();
      await tester.pump();
      expect(wakelock.isOn, isTrue);

      below.store.dispose();
      await tester.pump();
      expect(wakelock.isOn, isFalse);
    });
  });

  group('a channel opened on top of another', () {
    List<String> saved(TestApp app) => [
      for (final tab in app.settings.secondaryTabs) tab.displayName,
    ];

    testWidgets('keeps the chats added there', (tester) async {
      await withApp(tester, (app) async {
        final below = await _Tabs.open(app, ['Maple', 'Birch']);
        final above = _Tabs(app, 'Willow');
        for (final (tabs, chat) in [(above, 'Cedar'), (below, 'Aspen')]) {
          tabs.store.addTab(
            channelId: _idOf(chat),
            channelLogin: chat.toLowerCase(),
            displayName: chat,
          );
        }
        expect(saved(app), ['Birch', 'Cedar', 'Aspen']);
      });
    });

    testWidgets("doesn't bring back a chat closed there", (tester) async {
      await withApp(tester, (app) async {
        final below = await _Tabs.open(app, ['Maple', 'Birch', 'Cedar']);
        final above = _Tabs(app, 'Willow');
        above.store.removeTab(1);
        expect(saved(app), ['Cedar']);

        below.store.reorderTab(1, 2);
        expect(below.names, ['Maple', 'Cedar', 'Birch']);
        expect(saved(app), ['Cedar']);

        // Until someone opens it again.
        above.store.addTab(
          channelId: _idOf('Birch'),
          channelLogin: 'birch',
          displayName: 'Birch',
        );
        below.store.removeTab(1);
        expect(saved(app), ['Birch']);
      });
    });

    testWidgets('saves every open chat again once that is turned back on', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        final tabs = await _Tabs.open(app, ['Maple', 'Birch', 'Cedar']);
        // What the setting does.
        app.settings
          ..persistChatTabs = false
          ..secondaryTabs = []
          ..persistChatTabs = true;
        tabs.store.reorderTab(1, 2);
        expect(saved(app), ['Cedar', 'Birch']);
      });
    });
  });

  testWidgets('the screen may sleep when that setting is off', (tester) async {
    await withApp(tester, settings: {'keepScreenAwake': false}, (app) async {
      await _Tabs.open(app, ['Maple']);
      expect(app.phone.wakelock.isOn, isFalse);
    });
  });

  // The helper around each test fails when a timer or a connection is left.
  testWidgets('leaving the channel hangs up every chat, merged or not', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final tabs = await _Tabs.open(app, ['Maple', 'Birch'], close: false);
      await tabs.play({'do': 'merge'});

      tabs.store.dispose();

      expect(tabs.store.tabs, isEmpty);
      await tester.pumpUntil(
        () => app.sockets.chat.connections.every((chat) => !chat.isOpen),
        waitingFor: 'both chats to hang up',
      );
      expect(app.sockets.chat.attempts, 2);
    });
  });

  testWidgets('answers that arrive after the channel is left do no harm', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      const late = Duration(seconds: 5);
      app.http.mock
        ..onGet(
          'https://api.betterttv.net/3/cached/emotes/global',
          (server) => server.reply(200, <Object>[], delay: late),
        )
        ..onGet(
          'https://api.twitch.tv/helix/chat/badges',
          (server) => server.reply(500, <Object>[], delay: late),
        )
        ..onGet(
          _usersUrl,
          (server) => server.reply(200, reply([userJson()]), delay: late),
        );
      final tabs = await _Tabs.open(app, ['Maple', 'Birch'], close: false);
      await tabs.play({'do': 'merge'});
      tabs.store.dispose();

      await tester.pump(late);
      expect(tester.takeException(), isNull);
      expect(app.globalAssets.isLoaded, isTrue);
    });
  });
}

const _usersUrl = 'https://api.twitch.tv/helix/users';

/// The channel a chat connection is in, or null once it hung up.
String? _joined(FakeConnection chat) => !chat.isOpen
    ? null
    : chat.received
          .where((line) => line.startsWith('JOIN #'))
          .firstOrNull
          ?.substring('JOIN #'.length);

extension on TestApp {
  /// Runs [look] whenever the app would redraw. A change that goes unannounced
  /// leaves an old answer behind, as it would on the screen.
  void watch(void Function() look) => onClose(autorun((_) => look()).call);
}

/// Plays the steps of a case on the real store, with a chat server that
/// welcomes every chat that joins.
class _Tabs {
  _Tabs(this.app, String channel, {bool close = true})
    : store = ChatTabsStore(
        twitchApi: app.twitchApi,
        bttvApi: app.bttvApi,
        ffzApi: app.ffzApi,
        sevenTVApi: app.sevenTVApi,
        authStore: app.auth,
        settingsStore: app.settings,
        globalAssetsStore: app.globalAssets,
        primaryChannelId: _idOf(channel),
        primaryChannelLogin: channel.toLowerCase(),
        primaryDisplayName: channel,
      ) {
    if (close) app.onClose(store.dispose);
  }

  /// Opens [channels], connects them all and goes back to the first.
  static Future<_Tabs> open(
    TestApp app,
    List<dynamic> channels, {
    bool close = true,
  }) async {
    final tabs = _Tabs(app, channels.first, close: close);
    for (final channel in channels.skip(1)) {
      await tabs.play({'do': 'open', 'chat': channel});
    }
    await tabs.play({'do': 'choose', 'chat': channels.first});
    return tabs;
  }

  final TestApp app;
  final ChatTabsStore store;

  WidgetTester get tester => app.tester;

  List<String> get names => [for (final tab in store.tabs) tab.displayName];
  List<String> get connected => [
    for (final tab in store.tabs)
      if (tab.isActivated) tab.displayName,
  ];

  /// What the store said no to, in order.
  final refused = <String>[];
  final _welcomed = <FakeConnection>{};

  int _indexOf(String channel) => names.indexOf(channel);

  FakeConnection _connectionOf(String channel) => app.sockets.chat.connections
      .lastWhere((chat) => _joined(chat) == channel.toLowerCase());

  void answerUsers(List<dynamic> known) {
    for (final channel in _channels) {
      app.http.mock.onGet(
        _usersUrl,
        queryParameters: {'id': _idOf(channel)},
        (server) => server.reply(
          200,
          reply([
            if (known.contains(channel))
              userJson(id: _idOf(channel), name: channel),
          ]),
        ),
      );
    }
  }

  /// Waits, without moving the app's clock, until each connected chat has
  /// joined and been welcomed, and each closed one has hung up.
  Future<void> settle() async {
    final server = app.sockets.chat;
    List<String> joined() =>
        [for (final chat in server.connections) ?_joined(chat)]..sort();
    final expected = [for (final name in connected) name.toLowerCase()]..sort();
    await tester.pumpUntil(
      () => joined().join(' ') == expected.join(' '),
      waitingFor: 'exactly $expected to be joined',
    );
    for (final chat in server.connections) {
      if (!chat.isOpen || !_welcomed.add(chat)) continue;
      chat.send(':tmi.twitch.tv 001 rowan :Welcome, GLHF!\r\n');
      await tester.pumpUntilCaughtUp(chat);
    }
  }

  Future<void> playAll(List<dynamic> steps) async {
    await settle();
    for (final step in steps) {
      await play(step);
    }
  }

  Future<void> play(Map<String, dynamic> step) async {
    final chat = step['chat'] as String?;
    final text = step['text'] as String?;
    switch (step['do']) {
      case 'open':
        final added = store.addTab(
          channelId: _idOf(chat!),
          channelLogin: chat.toLowerCase(),
          displayName: chat,
        );
        if (!added) refused.add('open $chat');
      case 'close':
        if (!store.removeTab(_indexOf(chat!))) refused.add('close $chat');
      case 'choose':
        store.setActiveTab(_indexOf(chat!));
      case 'answer':
        // What replying to a merged message does: go to its chat, then reply.
        store.setActiveTab(_indexOf(chat!), silent: true);
        store.activeChatStore.replyingToMessage = IRCMessage.fromString(
          chatLine(text!),
        );
        store.activeChatStore.safeRequestFocus();
      case 'disconnect':
        store.deactivateTab(_indexOf(chat!));
      case 'move':
        store.reorderTab(_indexOf(chat!), step['to']);
      case 'merge' || 'unmerge':
        expect(store.mergedMode, step['do'] == 'unmerge');
        store.toggleMergedMode();
      case 'message':
        await _receive(chat!, [
          _line(chat, text!, step['at'], step['tags'] ?? const {}),
        ]);
      case 'many messages':
        await _receive(chat!, [
          for (var i = step['from'] as int; i <= step['to']; i++)
            _line(chat, '$i', i, const {}),
        ]);
      case 'room notice':
        await _receive(chat!, [
          '@msg-id=emote_only_on :tmi.twitch.tv NOTICE '
              '#${chat.toLowerCase()} :$text',
        ]);
      case 'shared message':
        answerSharedChat(app.http, [
          for (final channel in step['with']) _idOf(channel),
        ]);
        await _receive(chat!, [
          _line(chat, text!, step['at'], {'source-room-id': _idOf(chat)}),
        ]);
      case 'wait':
        await tester.pump(
          Duration(milliseconds: (step['seconds'] * 1000).round()),
        );
      case 'scroll up' || 'scroll down':
        await _scroll(
          chat == null
              ? store.mergedScrollController
              : store.tabs[_indexOf(chat)].chatStore!.scrollController,
          step['do'] == 'scroll up' ? 500 : 0,
        );
      case 'jump to latest':
        store.resumeMergedScroll();
        await tester.pump();
        expect(store.mergedScrollController.offset, 0);
      case 'touch':
        store.onMessageListPointerDown(1, Offset.zero);
      case 'drag':
        store.onMessageListPointerMove(1, Offset(0, step['pixels']));
      case 'let go':
        store.onMessageListPointerUp(1);
      case 'type':
        await tester.enterText(
          find.byWidgetPredicate(
            (box) =>
                box is TextField &&
                box.controller == store.activeChatStore.textController,
          ),
          text!,
        );
      case 'open emote menu':
        store.activeChatStore.unfocusInput();
        store.activeChatStore.assetsStore.showEmoteMenu = true;
      case 'send':
        store.activeChatStore.sendMessage(text!);
        await tester.pumpUntilCaughtUp(
          _connectionOf(store.activeTab.displayName),
        );
      case 'stop answering':
        _connectionOf(chat!).answersPings = false;
      case 'refuse':
        await _receive(chat!, [
          '@msg-id=msg_slowmode :tmi.twitch.tv NOTICE '
              '#${chat.toLowerCase()} :$text',
        ]);
      case 'confirm':
        await _receive(chat!, [
          '@display-name=Willow;id=sent-1 :tmi.twitch.tv USERSTATE '
              '#${chat.toLowerCase()}',
        ]);
      case 'twitch knows':
        answerUsers(step['channels']);
      case final other:
        throw ArgumentError('Unknown step $other');
    }
    await tester.pump();
    await settle();
  }

  String _line(String chat, String text, num at, Map<String, dynamic> tags) =>
      chatLine(
        text,
        channel: chat.toLowerCase(),
        id: '$chat-$text',
        tags: {
          'room-id': _idOf(chat),
          'tmi-sent-ts': '${_firstMessage + (at * 1000).round()}',
          ...tags,
        },
      );

  Future<void> _receive(String chat, List<String> lines) async {
    final connection = _connectionOf(chat);
    connection.send('${lines.join('\r\n')}\r\n');
    await tester.pumpUntilCaughtUp(connection);
  }

  /// Scrolls a list the way the chat screen has it: newest at the bottom, and
  /// 0 is the newest.
  Future<void> _scroll(ScrollController controller, double to) async {
    if (!controller.hasClients) {
      await app.show(
        Scaffold(
          body: ListView(
            controller: controller,
            reverse: true,
            children: const [SizedBox(height: 5000)],
          ),
        ),
      );
    }
    controller.jumpTo(to);
    await tester.pump();
  }
}

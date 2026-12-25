/// Plays the ordered steps of a chat case against the real chat and reads back
/// what follows. The steps are described in `test/cases/chat/README.md`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/irc.dart';
import 'package:frosty/screens/channel/chat/details/chat_details_store.dart';
import 'package:frosty/screens/channel/chat/stores/chat_assets_store.dart';
import 'package:frosty/screens/channel/chat/stores/chat_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobx/mobx.dart' show autorun, runInAction;

import '../../../support/cases.dart';
import '../../../support/fake_sockets.dart';
import '../../../support/records.dart';
import '../../../support/test_app.dart';

const welcome = ':tmi.twitch.tv 001 willow :Welcome, GLHF!';
const _history =
    'https://recent-messages.robotty.de/api/v2/recent-messages/mapletree';
const _sevenTvUser = 'https://7tv.io/v3/users/twitch';
const _moderated = 'https://api.twitch.tv/helix/moderation/channels';
const _emoteSet = 'https://api.twitch.tv/helix/chat/emotes/set';
const _sharedChat = 'https://api.twitch.tv/helix/shared_chat/session';

/// Runs every case in `test/cases/[path].json`.
///
/// Chat has already joined when the steps start, unless [joined] is false.
void runChatCases(String path, {bool joined = true}) {
  runWidgetCases(path, (tester, c) async {
    final given = c.given as Json;
    await withApp(
      tester,
      settings: given['settings'] as Json? ?? const {},
      secureStorage: {'default_token': 'FAKE-APP-TOKEN'},
      // Someone signed in would start as a guest otherwise.
      startUp: false,
      (app) async {
        final script = ChatScript._(tester, app, given);
        await script._open(
          needsScreen: c.when.any(
            (step) => (step as Json).keys.any(_onScreen.contains),
          ),
        );
        if (joined) await script._join();
        for (final step in c.when) {
          await script._play(step as Json);
        }
        final then = c.then as Json;
        // These count what the app did to the servers. One thing too many
        // would otherwise still be on its way when they are read.
        if (then.keys.any(
          const {'sentToSevenTv', 'openLines', 'tries', 'reports'}.contains,
        )) {
          await script._letLinesTalk();
        }
        if (then['sentToSevenTv'] case final List<dynamic> sent) {
          await tester.pumpUntil(
            () => app.sockets.events.received.length >= sent.length,
            waitingFor: 'the app to ask 7TV for changes',
          );
        }
        if (then['reports'] case final List<dynamic> reports) {
          await tester.pumpUntil(
            () => app.phone.firebase.errors.length >= reports.length,
            waitingFor: 'the app to report an error',
          );
        }
        if (then['openLines'] case final int open) {
          await tester.pumpUntil(
            () => script._openLines.length == open,
            waitingFor: '$open open lines, got ${script._openLines.length}',
          );
        }
        expect({for (final key in then.keys) key: script._read(key)}, then);
        // Known bugs can leave a line open, which would fail every such case.
        if (c.bug != null && script._hasLeft) {
          for (final line in script._openLines) {
            line.close();
          }
        }
      },
    );
  });
}

/// Whether chat takes back a message on its way when notice [id] arrives.
Future<bool> isRejection(WidgetTester tester, String id) async {
  var rejected = false;
  await withApp(tester, (app) async {
    final script = ChatScript._(tester, app, const {'signedInAs': 'willow'});
    await script._open(needsScreen: false);
    await script._join();
    await script._play({'userSends': 'Hello'});
    await script._play({
      'server': '@msg-id=$id :tmi.twitch.tv NOTICE #mapletree :No.',
    });
    rejected = !script.chat.isWaitingForAck;
  });
  return rejected;
}

/// Steps that need something on the screen to act on.
const _onScreen = {
  'userScrolls',
  'userTypes',
  'userTapsTextField',
  'userLeavesTextField',
};

class ChatScript {
  ChatScript._(this.tester, this.app, this.given);

  final WidgetTester tester;
  final TestApp app;
  final Json given;

  late final ChatStore chat;
  late final DateTime _start;
  FakeSocketServer get _server => app.sockets.chat;

  /// Chat's own lines from joining, which cases leave out.
  final _before = <IRCMessage>{};
  var _sentBefore = 0;
  var _askedWhatYouModerate = 0;

  /// The chat as it was last drawn. A change that doesn't lead to a redraw is
  /// one nobody sees.
  var _drawn = <({IRCMessage message, String? removal})>[];

  /// Each status line as it appeared, with the seconds since the steps began.
  final _timeline = <List<Object>>[];
  final _seen = <IRCMessage>{};
  var _finishedSleeping = 0;
  var _hasLeft = false;

  /// Requests on their way. Those a case answers late are not waited for.
  final _unanswered = <RequestOptions>[];
  var _silent = false;

  /// Once the line has been lost, time moves in small slices, so each try
  /// meets the server at the moment the app makes it.
  var _hasBeenLost = false;

  /// The same for the 7TV line.
  var _hasLostSevenTv = false;

  DateTime _now() => tester.binding.clock.now();

  // ── Setting up ──

  Future<void> _open({required bool needsScreen}) async {
    _answerRequests();
    app.http.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          _unanswered.add(options);
          handler.next(options);
        },
        onResponse: (response, handler) {
          _unanswered.remove(response.requestOptions);
          handler.next(response);
        },
        onError: (error, handler) {
          _unanswered.remove(error.requestOptions);
          handler.next(error);
        },
      ),
    );
    final login = given['signedInAs'] as String?;
    if (login != null) {
      await _signIn(login);
    } else {
      app.http.mock.onGet(
        'https://id.twitch.tv/oauth2/validate',
        (server) => server.reply(200, {'user_id': '', 'scopes': <String>[]}),
      );
      await tester.pumpThrough(app.auth.init());
    }
    _askedWhatYouModerate = app.http.requestsTo(_moderated).length;
    _start = _now();
    chat = _openChat();
    app.onClose(() {
      if (!_hasLeft) chat.dispose();
    });
    app.onClose(
      autorun((_) {
        for (final message in chat.messages) {
          final text = message.message ?? '';
          if (_isStatus(text) && _seen.add(message)) {
            _timeline.add([_seconds(), text]);
          }
        }
      }).call,
    );
    app.onClose(
      autorun((_) {
        _drawn = [
          for (final message in chat.renderMessages)
            (message: message, removal: _removal(message)),
        ];
      }).call,
    );
    if (needsScreen) {
      await app.show(
        Scaffold(
          body: Column(
            children: [
              TextField(
                controller: chat.textController,
                focusNode: chat.textFieldFocusNode,
              ),
              Expanded(
                child: ListView(
                  reverse: true,
                  controller: chat.scrollController,
                  children: const [SizedBox(height: 5000)],
                ),
              ),
            ],
          ),
        ),
      );
    }
    await _settle();
  }

  ChatStore _openChat() => ChatStore(
    twitchApi: app.twitchApi,
    auth: app.auth,
    settings: app.settings,
    channelId: '2002',
    channelName: 'mapletree',
    displayName: 'MapleTree',
    now: _now,
    chatDetailsStore: ChatDetailsStore(
      twitchApi: app.twitchApi,
      channelName: 'mapletree',
    ),
    assetsStore: ChatAssetsStore(
      twitchApi: app.twitchApi,
      bttvApi: app.bttvApi,
      ffzApi: app.ffzApi,
      sevenTVApi: app.sevenTVApi,
      globalAssetsStore: app.globalAssets,
    ),
  );

  void _answerRequests() {
    final history = given['history'];
    final wait = given['historyAnswersAfter'] as num?;
    if (history is List) {
      app.http.mock.onGet(
        _history,
        (server) => server.reply(200, {
          'messages': history,
        }, delay: wait == null ? null : _duration(wait)),
      );
    }
    final late = given['sevenTvAnswersAfter'] as num?;
    app.http.mock
      ..onGet(
        '$_sevenTvUser/2002',
        (server) => server.reply(
          200,
          _sevenTvAnswer('emote-set-1', given['emotes'] as List?),
          delay: late == null ? null : _duration(late),
        ),
      )
      ..onGet(
        '$_sevenTvUser/3003',
        (server) => server.reply(
          200,
          _sevenTvAnswer('emote-set-2', given['guestEmotes'] as List?),
        ),
      )
      ..onGet(
        _emoteSet,
        (server) => server.reply(
          200,
          reply([
            for (final name in given['ownEmotes'] as List? ?? const [])
              {'id': 'id-of-$name', 'name': name, 'emote_type': 'globals'},
          ]),
        ),
      )
      ..onGet(
        'https://api.betterttv.net/3/cached/users/twitch/2002',
        (server) => server.reply(200, {
          'channelEmotes': <Json>[],
          'sharedEmotes': [
            for (final name in given['bttvEmotes'] as List? ?? const [])
              {'id': 'id-of-$name', 'code': name},
          ],
        }),
      )
      ..onGet(
        'https://api.frankerfacez.com/v1/room/id/2002',
        (server) => server.reply(200, {
          'room': {'set': 1},
          'sets': {
            '1': {
              'emoticons': [
                for (final name in given['ffzEmotes'] as List? ?? const [])
                  {
                    'name': name,
                    'width': 32,
                    'height': 32,
                    'owner': {'display_name': 'Hazel', 'name': 'hazel'},
                    'urls': {'1': 'https://cdn.example.com/$name'},
                  },
              ],
            },
          },
        }),
      );
    for (final id in ['2002', ...?given['sharedWith'] as List?]) {
      app.http.mock.onGet(
        'https://api.twitch.tv/helix/users',
        queryParameters: {'id': id},
        (server) => server.reply(200, reply([userJson(id: '$id')])),
      );
    }
    app.http.mock.onGet(
      _sharedChat,
      (server) => server.reply(
        200,
        reply([
          if (given['sharedWith'] case final List<dynamic> partners)
            {
              'session_id': 'session-1',
              'host_broadcaster_id': '2002',
              'participants': [
                for (final id in ['2002', ...partners]) {'broadcaster_id': id},
              ],
              'created_at': recordTime,
              'updated_at': recordTime,
            },
        ]),
      ),
    );
  }

  static Json _sevenTvAnswer(String set, List<dynamic>? emotes) => {
    'emote_set': {
      'id': set,
      'emotes': [for (final name in emotes ?? const []) _sevenTvEmote('$name')],
    },
  };

  static Json _sevenTvEmote(String name) => {
    'id': 'id-of-$name',
    'name': name,
    'data': {
      'id': 'id-of-$name',
      'name': name,
      'flags': 0,
      'host': {
        'url': '//cdn.example.com/$name',
        'files': [
          {'name': '1x.webp', 'width': 32, 'height': 32, 'format': 'WEBP'},
        ],
      },
    },
  };

  Future<void> _signIn(String login) => app.signIn(
    user: userJson(id: '9001', name: _named(login)),
    moderator: given['moderator'] == true,
    blocked: [
      for (final login in given['blocked'] as List? ?? const [])
        {
          'user_id': 'id-of-$login',
          'user_login': login,
          'display_name': _named('$login'),
        },
    ],
  );

  Future<void> _join() async {
    if (given['settings']?['show7TVEmotes'] != false &&
        given['sevenTvAnswersAfter'] == null) {
      await tester.pumpUntil(
        () => chat.assetsStore.sevenTvEmoteSetId != null,
        waitingFor: 'the emotes to load',
      );
    }
    _before.addAll(chat.messages.where((m) => !_isStatus(m.message ?? '')));
    _server.send('$welcome\r\n');
    for (final name in given['chatters'] as List? ?? const []) {
      _server.send('${chatLine('Hi', from: '$name')}\r\n');
    }
    await _catchUp();
    _before.addAll(chat.messageBuffer);
    if (chat.settings.show7TVEmotes && given['sevenTvAnswersAfter'] == null) {
      await tester.pumpUntil(
        () => app.sockets.events.received.isNotEmpty,
        waitingFor: 'the app to ask 7TV for changes',
      );
    }
    _sentBefore = _server.received.length;
  }

  // ── Steps ──

  Future<void> _play(Json step) async {
    if (step['after'] case final num seconds) await _pass(_duration(seconds));

    for (final MapEntry(key: what, :value) in step.entries) {
      switch (what) {
        case 'after':
          break;
        case 'server':
          final lines = value is List ? value.cast<String>() : ['$value'];
          await _serverSends(lines);
        case 'serverRepeats':
          final {'line': String line, 'times': int times} = value as Map;
          await _serverSends([
            for (var n = 1; n <= times; n++) line.replaceAll('{n}', '$n'),
          ]);
        case 'connection':
          await _changeConnection('$value');
        case 'sevenTv':
          for (final event in value is List ? value : [value]) {
            app.sockets.events.send(jsonEncode(event));
          }
          await _catchUpSevenTv();
        case 'sevenTvConnection' when value == 'is refused':
          app.sockets.events.refusing = true;
        case 'sevenTvConnection' when value == 'is accepted':
          app.sockets.events.refusing = false;
        case 'sevenTvConnection':
          _hasLostSevenTv = true;
          final connection = app.sockets.events.latest;
          value == 'closes' ? connection.close() : connection.drop();
          await tester.pumpUntil(
            () => !connection.isOpen,
            waitingFor: 'the 7TV line to end',
          );
          await _catchUpSevenTv();
        case 'videoLag':
          runInAction(
            () => app.settings.syncedChatDelay = (value as num).toDouble(),
          );
        case _ when what.startsWith('user'):
          await _act(what, value);
        default:
          throw ArgumentError('No step is called "$what"');
      }
    }
    await tester.pump(Duration.zero);
    await _settle();
  }

  Future<void> _act(String what, dynamic value) async {
    switch (what) {
      case 'userSends':
        chat.textController.text = '$value';
        chat.sendMessage('$value');
        // A silent server still reads, but nothing else waits for it.
        if (_silent) await _letLinesTalk();
      case 'userSendsText':
        chat.sendMessage(chat.textController.text);
      case 'userMergesChats':
        await app.show(const SizedBox());
      case 'userTypes':
        await tester.enterText(find.byType(TextField), '$value');
      case 'userReplacesText':
        chat.textController.text = '$value';
      case 'userMovesCursor':
        chat.textController.selection = TextSelection.collapsed(
          offset: value as int,
        );
      case 'userPicksEmote':
        chat.addEmote(emote(name: '$value'));
      case 'userPicksSuggestion':
        chat.addEmote(
          chat.matchingEmotes.singleWhere((emote) => emote.name == value),
          autocompleteMode: true,
        );
      case 'userRepliesTo':
        chat.replyingToMessage = chat.messages.firstWhere(
          (message) => message.tags['id'] == value,
        );
      case 'userScrolls':
        switch (value) {
          case 'up':
            chat.scrollController.jumpTo(200);
          case 'down':
            chat.scrollController.jumpTo(0);
          case 'to the latest':
            chat.resumeScroll();
          default:
            throw ArgumentError('Nobody scrolls "$value"');
        }
      case 'userTouches':
        chat.onMessageListPointerDown(_finger(value), _place(value));
      case 'userDrags':
        chat.onMessageListPointerMove(_finger(value), _place(value));
      case 'userLifts':
        chat.onMessageListPointerUp(_finger(value));
      case 'userSearches':
        chat.chatDetailsStore.textController.text = '$value';
      case 'userChanges':
        runInAction(() => (value as Json).forEach(_changeSetting));
      case 'userSignsIn':
        await _causingANewTry(() => _signIn('$value'));
      case 'userSignsOut':
        await _causingANewTry(() => tester.pumpThrough(app.auth.logout()));
      case 'userTaps':
        final message = chat.messages.lastWhere((m) => m.actionLabel == value);
        await _causingANewTry(message.actionCallback!);
      case 'userTapsTextField':
        chat.safeRequestFocus();
        await tester.pump(Duration.zero);
      case 'userLeavesTextField':
        chat.unfocusInput();
        await tester.pump(Duration.zero);
      case 'userOpensEmoteMenu':
        chat.assetsStore.showEmoteMenu = true;
      case 'userExpandsChat':
        chat.expandChat = true;
      case 'userDismissesNotification':
        chat.clearNotification();
      case 'userReconnects':
        await _causingANewTry(() => unawaited(chat.connectToChat()));
      case 'userBlocks':
        app.http.mock.onPut(
          'https://api.twitch.tv/helix/users/blocks',
          (server) => server.reply(204, null),
        );
        await tester.pumpThrough(
          app.auth.user.block(
            targetId: 'id-of-$value',
            displayName: _named('$value'),
          ),
        );
      case 'userOpensDeleted':
        chat.revealMessage('$value');
      case 'userUnbans':
        chat.clearUserBanState('$value');
      case 'userSpotlights':
        chat.sharedChatBubbles.toggleFocus('$value');
      case 'userHides':
        chat.sharedChatBubbles.hide('$value');
      case 'userUnhides':
        chat.sharedChatBubbles.show('$value');
      case 'userSetsSleepTimer':
        chat.updateSleepTimer(
          duration: _duration(value as num),
          onTimerFinished: () => _finishedSleeping++,
        );
      case 'userCancelsSleepTimer':
        chat.cancelSleepTimer();
      case 'userLeaves':
        _hasLeft = true;
        chat.dispose();
        await tester.pump(Duration.zero);
      default:
        throw ArgumentError('No step is called "$what"');
    }
  }

  void _changeSetting(String name, dynamic value) {
    final settings = app.settings;
    switch (name) {
      case 'showVideo':
        settings.showVideo = value as bool;
      case 'chatDelay':
        settings.chatDelay = (value as num).toDouble();
      case 'mutedWords':
        settings.mutedWords = (value as List).cast();
      case 'matchWholeWord':
        settings.matchWholeWord = value as bool;
      case 'show7TVEmotes':
        settings.show7TVEmotes = value as bool;
      case 'showBTTVEmotes':
        settings.showBTTVEmotes = value as bool;
      case 'showBTTVBadges':
        settings.showBTTVBadges = value as bool;
      case 'showFFZEmotes':
        settings.showFFZEmotes = value as bool;
      case 'showFFZBadges':
        settings.showFFZBadges = value as bool;
      case 'showTwitchEmotes':
        settings.showTwitchEmotes = value as bool;
      case 'showTwitchBadges':
        settings.showTwitchBadges = value as bool;
      default:
        throw ArgumentError('No step changes "$name"');
    }
  }

  Future<void> _changeConnection(String how) async {
    switch (how) {
      case 'drops':
        await _losingTheLine((line) => line.drop());
      case 'closes':
        await _losingTheLine((line) => line.close());
      case 'goes silent':
        _silent = true;
        _server.latest.answersPings = false;
      case 'is refused':
        _server.refusing = true;
      case 'is accepted':
        _server.refusing = false;
      default:
        throw ArgumentError('A connection never "$how"');
    }
  }

  // ── Keeping up with the real sockets ──

  /// Gives a line the app may have just opened the time to reach its server
  /// and say something. Another line on this machine goes back and forth
  /// meanwhile, so this takes as long as that does and no guessed wait.
  Future<void> _letLinesTalk() async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() async {
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final answered = server.first.then((other) async {
          await other.first;
          other.destroy();
        });
        final line = await Socket.connect(server.address, server.port);
        line.add([1]);
        await answered;
        line.destroy();
      });
      await tester.pump(Duration.zero);
    }
  }

  Future<void> _serverSends(List<String> lines) async {
    final connection = _server.latest;
    connection.send('${lines.join('\r\n')}\r\n');
    // Asked to reconnect, the app hangs up and tries again. Refused, it hangs up.
    if (lines.contains(':tmi.twitch.tv RECONNECT') ||
        lines.any((line) => line.startsWith(':tmi.twitch.tv NOTICE * :'))) {
      _hasBeenLost = true;
      await tester.pumpUntil(
        () => !connection.isOpen,
        waitingFor: 'the app to hang up',
      );
    }
    await _settle();
  }

  /// Ends the open line with [end], then waits until the app has noticed and
  /// has either connected again or begun to wait.
  Future<void> _losingTheLine(void Function(FakeConnection line) end) async {
    _hasBeenLost = true;
    final line = _server.latest;
    final statuses = _timeline.length;
    end(line);
    await tester.pumpUntil(
      () => !line.isOpen && _timeline.length > statuses,
      waitingFor: 'the app to notice the lost line',
    );
    _silent = false;
    await _settle();
  }

  /// Runs [action], then waits until the try it leads to has been answered.
  Future<void> _causingANewTry(FutureOr<void> Function() action) async {
    _hasBeenLost = true;
    final tries = _server.attempts;
    final connections = _server.connections.length;
    final statuses = _timeline.length;
    await action();
    await _waitForTry(tries, connections, statuses);
    await _settle();
  }

  Future<void> _waitForTry(int tries, int connections, int statuses) =>
      tester.pumpUntil(
        () =>
            _server.attempts > tries &&
            (_server.refusing
                ? _timeline.length > statuses
                : _server.connections.length > connections),
        waitingFor: 'the app to connect again',
      );

  /// Whether a try is on its way that the server has yet to answer.
  bool get _isWaitingForServer {
    if (_server.attempts == 0 && _historyIsPending && _seconds() < 7) {
      return false;
    }
    if (_server.connections.isNotEmpty && _server.latest.isOpen) {
      return _server.latest.received.length < 4;
    }
    final status = _timeline.lastOrNull?.last as String? ?? '';
    return !status.startsWith('Reconnecting in ') &&
        !status.startsWith('Chat disconnected') &&
        !status.startsWith('Twitch refused');
  }

  bool get _historyIsPending =>
      _seconds() < (given['historyAnswersAfter'] as num? ?? 0);

  Future<void> _settle() async {
    if (_hasLeft || _silent) return;
    await tester.pumpUntil(
      () => !_isWaitingForServer,
      waitingFor: 'the app to hear from the server',
    );
    await _catchUp();
    await tester.pumpUntil(
      () => _unanswered.every(_isLate),
      waitingFor: 'answers to its requests',
    );
  }

  bool _isLate(RequestOptions request) => switch ('${request.uri}') {
    _history => _historyIsPending,
    '$_sevenTvUser/2002' =>
      _seconds() < (given['sevenTvAnswersAfter'] as num? ?? 0),
    _ => false,
  };

  /// Waits until the app has read every line sent to it and the server has
  /// read every line from the app.
  Future<void> _catchUp() async {
    if (_server.connections.isEmpty || !_server.latest.isOpen) return;
    final connection = _server.latest;
    bool isPong(String line) => line == 'PONG :tmi.twitch.tv';
    final before = connection.received.where(isPong).length;
    connection.send('PING :tmi.twitch.tv\r\n');
    await tester.pumpUntil(
      () =>
          !connection.isOpen ||
          connection.received.where(isPong).length > before,
      waitingFor: 'the app to catch up',
    );
    // This one answered the test, not the case.
    final own = connection.received.lastIndexWhere(isPong);
    if (connection.isOpen && own != -1) connection.received.removeAt(own);
  }

  /// 7TV has no line the app answers, so this lets chat go back and forth
  /// after it. Everything runs on one machine in one queue, in order.
  Future<void> _catchUpSevenTv() async {
    for (var i = 0; i < 3; i++) {
      await _catchUp();
    }
  }

  Future<void> _pass(Duration time) async {
    var left = time;
    while (left > Duration.zero) {
      var slice = left;
      if (!_silent) {
        final most = _hasBeenLost || _hasLostSevenTv || !chat.isConnected
            ? const Duration(milliseconds: 100)
            : const Duration(seconds: 30);
        if (slice > most) slice = most;
      }
      left -= slice;
      final tries = _server.attempts;
      final connections = _server.connections.length;
      final statuses = _timeline.length;
      await tester.pump(slice);
      final isTrying = _timeline
          .skip(statuses)
          .any((status) => '${status.last}'.startsWith('Reconnecting... '));
      if (isTrying && !_hasLeft) {
        _silent = false;
        _hasBeenLost = true;
        await _waitForTry(tries, connections, statuses);
      }
      if (_hasLostSevenTv) await _catchUpSevenTv();
      if (left > Duration.zero) await _settle();
    }
  }

  // ── Reading what follows ──

  double _seconds() => _now().difference(_start).inMilliseconds / 1000;

  List<FakeConnection> get _openLines => [
    ..._server.connections,
    ...app.sockets.events.connections,
  ].where((connection) => connection.isOpen).toList();

  Iterable<IRCMessage> get _shown => _drawn
      .map((drawn) => drawn.message)
      .where((message) => !_before.contains(message));

  Object? _read(String what) => switch (what) {
    'shown' => [for (final message in _shown) _line(message)],
    'howMany' => _shown.length,
    'first' => _line(_shown.first),
    'last' => _line(_shown.last),
    'missed' => chat.messageBuffer.length,
    'kept' => chat.messages.length,
    'oldestKept' => _line(chat.messages.first),
    'removed' => {
      for (final (:message, :removal) in _drawn) message.tags['id']: ?removal,
    },
    'sent' => _server.received.skip(_sentBefore).toList(),
    'tries' => _server.attempts,
    'timeline' => _timeline,
    'connected' => chat.isConnected,
    'openLines' => _openLines.length,
    'sending' => chat.isWaitingForAck,
    'typed' => chat.textController.text,
    'cursor' => chat.textController.selection.baseOffset,
    'notification' => chat.notification,
    'vibrations' => app.phone.system.haptics,
    'replyingTo' => chat.replyingToMessage?.tags['id'],
    'lastMessage' => _details(_shown.last),
    'canUnban' => [
      for (final id in ['1001', '1002', '1003'])
        if (chat.isUserBannedOrTimedOut(id)) id,
    ],
    'found' => chat.chatDetailsStore.filteredUsers.toList(),
    'roomModes' => {
      'emoteOnly': chat.chatDetailsStore.roomState.emoteOnly,
      'followersOnly': chat.chatDetailsStore.roomState.followersOnly,
      'uniqueOnly': chat.chatDetailsStore.roomState.r9k,
      'slow': chat.chatDetailsStore.roomState.slowMode,
      'subscribersOnly': chat.chatDetailsStore.roomState.subMode,
    },
    'faded' => [
      for (final message in _shown)
        if (chat.shouldFadeMessage(
          sourceChannelId: message.sourceChannelId,
          overrideCurrentChannelId: given['mergedAs'] as String?,
        ))
          message.tags['id'],
    ],
    'spotlighted' => chat.sharedChatBubbles.focusedChannelIds.toList(),
    'hidden' => chat.sharedChatBubbles.hiddenChannelIds.toList(),
    'isShared' => chat.isInSharedChatMode,
    'asksWhoShares' => app.http.requestsTo(_sharedChat).length,
    'sentToSevenTv' => [
      for (final line in app.sockets.events.received) jsonDecode(line),
    ],
    'sevenTvTries' => app.sockets.events.attempts,
    'emotes' => chat.assetsStore.emoteToObject.keys.toList()..sort(),
    'asksWhatYouModerate' =>
      app.http.requestsTo(_moderated).length - _askedWhatYouModerate,
    'asksForEmoteSets' => [
      for (final request in app.http.requestsTo(_emoteSet))
        request.uri.queryParameters['emote_set_id'],
    ],
    'asksForEmotes' => app.http.requestsTo('$_sevenTvUser/2002').length,
    'emotesInLast' => _shown.last.localEmotes?.keys.toList(),
    'opened' => chat.revealedMessageIds.toList(),
    'joinedBefore' => chat.hasConnected,
    'reports' => [
      for (final report in app.phone.firebase.errors) ?report.reason,
    ],
    'emoteMenuIsOpen' => chat.assetsStore.showEmoteMenu,
    'isExpanded' => chat.expandChat,
    'showsSendButton' => chat.showSendButton,
    'emoteChoices' => [for (final emote in chat.matchingEmotes) emote.name],
    'chatterChoices' => chat.matchingChatters,
    'recentEmotes' => [
      for (final emote in chat.assetsStore.recentEmotes) emote.name,
    ],
    'sleepLeft' => chat.timeRemaining.inSeconds,
    'sleepFinished' => _finishedSleeping,
    _ => throw ArgumentError('Nothing reads "$what"'),
  };

  static bool _isStatus(String text) =>
      text.startsWith('Reconnect') ||
      text.startsWith('Chat disconnected') ||
      text.startsWith('Twitch refused') ||
      text.startsWith('Chat will sync');

  static String _line(IRCMessage message) {
    final text = message.message;
    final system = message.tags['system-msg'];
    final from = message.tags['display-name'] ?? message.user;
    final said = from == null || text == null
        ? text
        : message.action == true
        ? '$from $text'
        : '$from: $text';
    return [?system, ?said].join(' | ');
  }

  static String? _removal(IRCMessage message) => switch (message.command) {
    Command.clearMessage => 'deleted',
    Command.clearChat => switch (message.tags['ban-duration']) {
      final seconds? => 'timed out for $seconds seconds',
      null => 'banned',
    },
    _ => null,
  };

  static Json _details(IRCMessage message) => {
    'id': message.tags['id'],
    'userId': message.tags['user-id'],
    'sentAt': DateTime.fromMillisecondsSinceEpoch(
      int.parse(message.tags['tmi-sent-ts']!),
      isUtc: true,
    ).toIso8601String(),
    'repliesTo': message.tags['reply-parent-msg-id'],
    'repliesToName': message.tags['reply-parent-display-name'],
    'repliesToText': message.tags['reply-parent-msg-body'],
  };

  static Duration _duration(num seconds) =>
      Duration(milliseconds: (seconds * 1000).round());

  static String _named(String login) =>
      login[0].toUpperCase() + login.substring(1);

  static int _finger(dynamic value) =>
      value is int ? value : (value as Json)['finger'] as int;

  static Offset _place(dynamic value) {
    final [x, y] = (value as Json)['at'] as List;
    return Offset((x as num).toDouble(), (y as num).toDouble());
  }
}

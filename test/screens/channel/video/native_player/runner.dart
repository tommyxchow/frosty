/// Acts out the shared cases for the phone's own video player.
///
/// What the words in a case mean is in `test/cases/player/native.md`.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/video/native_video.dart';
import 'package:frosty/screens/channel/video/native_video_store.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../../support/cases.dart';
import '../../../../support/fake_player.dart';
import '../../../../support/records.dart';
import '../../../../support/test_app.dart';
import '../../../../support/uncaught.dart';

const _streams = 'https://api.twitch.tv/helix/streams';
const _channels = 'https://api.twitch.tv/helix/channels';
const _users = 'https://api.twitch.tv/helix/users';
const _permission = 'https://gql.twitch.tv/gql';

/// Opens Rowan's channel as [c] says, acts out its events, and checks what the
/// app asked for and showed.
Future<void> actOut(WidgetTester tester, Case c) async {
  final given = c.given as Json;
  final then = c.then as Json;
  _refuseUnknown(given, const {
    'phone',
    'channel',
    'channelTakes',
    'permission',
    'permissionTakes',
    'webToken',
    'loads',
    'subscribersOnly',
    'qualities',
    'behind',
    'settings',
    'chatDelayBefore',
    'saved',
    'ready',
    'playing',
    'pictureInPicture',
    'autoPictureInPicture',
  });
  _refuseUnknown(then, const {
    'asks',
    'checks',
    'shows',
    'vibrations',
    'reports',
    'stillWaiting',
    'until',
  });

  await withApp(
    tester,
    (app) async {
      final play = NativePlayerRun._(tester, app, given);
      final escaped = <Object>[];
      await catchingUncaught(
        () => play._live(c.when, then),
        (error, _) => escaped.add(error),
        zone: _noting(play._timers),
      );

      if (escaped.isNotEmpty) {
        throw TestFailure('Uncaught error: ${escaped.first}');
      }
      if (then['asks'] case final List<dynamic> asks) {
        expect(play.asks, asks, reason: 'what the app asked for');
      }
      if (then['checks'] case final List<dynamic> checks) {
        expect(play.checks, checks, reason: 'when it checked for a stream');
      }
      if (then['vibrations'] case final List<dynamic> vibrations) {
        expect(app.phone.system.haptics, vibrations, reason: 'vibrations');
      }
      if (then['reports'] case final List<dynamic> reports) {
        expect(
          [
            for (final each in app.phone.firebase.errors)
              // The HTTP client reports its own failures, by address.
              if (!each.reason!.contains('https://')) each.reason,
          ],
          reports,
          reason: 'crash reports',
        );
      }
    },
    settings: given['settings'] as Json? ?? const {},
    preferences: {
      for (final MapEntry(:key, :value)
          in (given['saved'] as Json? ?? const {}).entries)
        'last_stream_quality_$key': value as Object,
    },
  );
}

/// Notes every timer started in [timers], with the time it was set for.
ZoneSpecification _noting(Map<Timer, Duration> timers) => ZoneSpecification(
  createTimer: (_, parent, zone, duration, callback) {
    final timer = parent.createTimer(zone, duration, callback);
    timers[timer] = duration;
    return timer;
  },
  createPeriodicTimer: (_, parent, zone, period, callback) {
    final timer = parent.createPeriodicTimer(zone, period, callback);
    timers[timer] = period;
    return timer;
  },
);

void _refuseUnknown(Json json, Set<String> known) {
  final unknown = {...json.keys}..removeAll(known);
  if (unknown.isNotEmpty) throw StateError('Unknown words: $unknown');
}

/// One open channel and everything that happens to it.
class NativePlayerRun {
  NativePlayerRun._(this._tester, this._app, this._given);

  final WidgetTester _tester;
  final TestApp _app;
  final Json _given;

  late final NativeVideoStore video;
  FakePlayer get _player => _app.phone.player;

  /// Time since the channel opened, in tenths of a second.
  int _tenths = 0;
  int _busyUntil = 10;
  late final DateTime _opened;

  /// Whether the player's current view has said it is ready.
  var _greeted = false;
  var _left = false;

  final _timers = <Timer, Duration>{};

  /// Ends when a player that went quiet answers again.
  Completer<void>? _quiet;

  final asks = <Json>[];
  final checks = <num>[];
  var _seenCalls = 0;
  var _seenPipCalls = 0;
  var _seenRequests = 0;

  num get _now => _tenths % 10 == 0 ? _tenths ~/ 10 : _tenths / 10;

  /// Opens the channel and acts out [events], checking what [then] says is
  /// shown along the way.
  Future<void> _live(List<dynamic> events, Json then) async {
    await _open();
    if (_given['playing'] == true) {
      await _runTo(10);
      await _act({'player': 'play'});
      await _settle();
      _forget();
    }
    await _follow(events.cast<Json>(), then);
  }

  Future<void> _open() async {
    if (_given['webToken'] == true) {
      await _app.signIn();
      _app.phone.cookies.twitchToken = 'FAKE-WEB-TOKEN';
      _app.auth.handleNavigation(
        request: const NavigationRequest(
          url: 'https://www.twitch.tv/?no-reload=true',
          isMainFrame: true,
        ),
        findLoginPage: () => null,
      );
      await _tester.pump();
      if (_app.auth.gqlToken == null) throw StateError('No web token');
    }
    _app.http.mock.onGet(
      _users,
      (server) => server.reply(200, reply([userJson()])),
      queryParameters: {'id': '1001'},
    );
    _channelTakes = _given['channelTakes'] as num? ?? 0;
    _answerAboutChannel(_given['channel'] as String? ?? 'live');
    _answerPermission(_given['permission'] as String? ?? 'granted');
    _answerLoads(_given['loads'] as String? ?? 'work');
    _offer(_given['qualities'] as List<dynamic>? ?? const []);
    _behind = (_given['behind'] as num?)?.toDouble();
    _answerFromPlayer();
    _app.phone.pip
      ..isAvailable = _given['pictureInPicture'] as bool? ?? true
      ..startsByItself = _given['autoPictureInPicture'] as bool? ?? true;

    if (_given['chatDelayBefore'] case final num delay) {
      _app.settings.syncedChatDelay = delay.toDouble();
    }

    _forget();
    _opened = _tester.binding.clock.now();
    video = NativeVideoStore(
      userLogin: 'rowan',
      userId: '1001',
      displayName: 'Rowan',
      twitchApi: _app.twitchApi,
      twitchGqlApi: _app.twitchGqlApi,
      authStore: _app.auth,
      settingsStore: _app.settings,
      now: _tester.binding.clock.now,
      operatingSystem: _given['phone'] as String? ?? 'ios',
    );
    _app.onClose(() {
      if (!_left) video.dispose();
    });
    await _app.show(
      Scaffold(
        // As on the channel screen, there is no player while video is off.
        body: Observer(
          builder: (_) => _app.settings.showVideo
              ? NativeVideo(nativeVideoStore: video)
              : const SizedBox(),
        ),
      ),
    );
    await _settle();
  }

  // ── What Twitch and the player answer ──

  late String _channel;
  late num _channelTakes;
  double? _behind;

  void _answerAboutChannel(String channel) {
    _channel = channel;
    final takes = _channelTakes == 0
        ? null
        : Duration(milliseconds: (_channelTakes * 1000).round());
    final (stream, about) = switch (channel) {
      'live' => (reply([streamJson()]), reply([channelJson()])),
      'offline' => (reply([]), reply([channelJson()])),
      'unreachable' => (null, null),
      _ => throw StateError('Unknown channel answer: $channel'),
    };
    _app.http.mock
      ..onGet(
        _streams,
        (server) => server.reply(
          stream == null ? 500 : 200,
          stream ?? {},
          delay: takes,
        ),
      )
      ..onGet(
        _channels,
        (server) => server.reply(about == null ? 500 : 200, about ?? {}),
      );
  }

  void _answerPermission(String permission) {
    final restricted = [
      for (final name in _given['subscribersOnly'] as List<dynamic>? ?? [])
        '"$name"',
    ].join(',');
    final granted = {
      'data': {
        'streamPlaybackAccessToken': {
          'value': '{"chansub":{"restricted_bitrates":[$restricted]}}',
          'signature': 'FAKE-SIGNATURE',
        },
      },
    };
    final takes = Duration(seconds: _given['permissionTakes'] as int? ?? 0);
    final (asViewer, asGuest) = switch (permission) {
      'granted' => (200, 200),
      'refused' => (500, 500),
      'web token expired' => (401, 200),
      'web token failing' => (500, 200),
      _ => throw StateError('Unknown permission answer: $permission'),
    };
    _app.http.mock
      ..onPost(
        _permission,
        (server) =>
            server.reply(asGuest, asGuest == 200 ? granted : {}, delay: takes),
        data: Matchers.any,
      )
      ..onPost(
        _permission,
        (server) => server.reply(
          asViewer,
          asViewer == 200 ? granted : {},
          delay: takes,
        ),
        data: Matchers.any,
        headers: {'Authorization': 'OAuth FAKE-WEB-TOKEN'},
      );
  }

  void _answerLoads(String loads) => _player.answers['load'] = switch (loads) {
    'work' => null,
    'fail' => PlatformException(code: 'FAKE-LOAD-FAILURE'),
    _ => throw StateError('Unknown load answer: $loads'),
  };

  /// Answers what the app waits for, or keeps it waiting while quiet.
  void _answerFromPlayer() {
    final quiet = _quiet?.future;
    _player.answers['getLatencyToLive'] = quiet == null
        ? _behind
        : quiet.then<Object?>((_) => _behind);
    _player.answers['setQuality'] = quiet;
  }

  List<Map<String, Object?>> _asPlayerQualities(List<dynamic> qualities) => [
    for (final label in qualities.cast<String>())
      {
        'label': label,
        'url': 'https://example.com/$label.m3u8',
        'width': label == 'audio_only' ? 0 : 1280,
        'height': label == 'audio_only' ? 0 : 720,
        'isAuto': label == 'auto',
      },
  ];

  void _offer(List<dynamic> qualities) =>
      _player.answers['getAvailableQualities'] = _asPlayerQualities(qualities);

  // ── Events ──

  Future<void> _act(Json event) async {
    _busyUntil = _tenths + 10;
    // Everything else says one thing at a time.
    if (event['player'] != 'error' && event['player'] != 'qualities') {
      final words = event.keys.where((key) => key != 'at');
      if (words.length != 1) throw StateError('Too many words: $event');
    }
    switch (event) {
      case {'player': 'qualities', 'are': final List<dynamic> qualities}:
        _player.report('qualityChange', {
          'qualities': _asPlayerQualities(qualities),
        });
      case {'player': 'ad starts'}:
        _player.report('adBreakChanged', {'isActive': true});
      case {'player': 'ad ends'}:
        _player.report('adBreakChanged', {'isActive': false});
      case {'player': 'picture in picture starts'}:
        _player.reportPip(started: true);
      case {'player': 'picture in picture stops'}:
        _player.reportPip(started: false);
      case {'player': 'error'}:
        _refuseUnknown(event, const {
          'at',
          'player',
          'message',
          'code',
          'statusCode',
        });
        _player.report('error', {
          for (final key in ['message', 'code', 'statusCode'])
            if (event[key] case final Object value) key: value,
        });
      case {'player': 'goes quiet'}:
        _quiet = Completer();
        _answerFromPlayer();
      case {'player': 'answers again'}:
        _quiet!.complete();
        _quiet = null;
        _answerFromPlayer();
      case {'player': 'ready'}:
        _greet();
      case {
        'player': 'play' || 'pause' || 'buffering' || 'loading' || 'completed',
      }:
        _player.report(event['player'] as String);
      // The player only says what it does, not who told it to.
      case {'lockScreen': 'play' || 'pause'}:
        _player.report(event['lockScreen'] as String);

      case {'tap': 'video'}:
        video.handleVideoTap();
      case {'tap': 'play or pause'}:
        video.handlePausePlay();
      case {'tap': 'refresh'}:
        await video.handleRefresh();
      case {'tap': 'picture in picture'}:
        video.togglePictureInPicture();
      case {'hold': 'video'}:
        video.handleToggleOverlay();
      case {'pick': final String quality}:
        // The picker itself waits for nothing.
        video.setStreamQuality(quality).ignore();
      case {'videoOn': final bool on}:
        _app.settings.showVideo = on;
      case {'app': 'comes back'}:
        video.handleAppResume();
      case {'anotherChannel': 'opens on top'}:
        video.setCovered(true);
      case {'anotherChannel': 'goes away'}:
        video.setCovered(false);
      case {'android': 'picture in picture starts'}:
        video.handleAndroidPipChanged(true);
      case {'android': 'picture in picture stops'}:
        video.handleAndroidPipChanged(false);
      case {'android': 'picture in picture is closed'}:
        video
          ..handleAndroidPipChanged(false)
          ..handleAndroidPipClosed();
      case {'leave': true}:
        _left = true;
        await _tester.pumpWidget(const SizedBox());
        video.dispose();

      case {'channel': final String channel}:
        _answerAboutChannel(channel);
      case {'channelTakes': final num seconds}:
        _channelTakes = seconds;
        _answerAboutChannel(_channel);
      case {'permission': final String permission}:
        _answerPermission(permission);
      case {'loads': final String loads}:
        _answerLoads(loads);
      case {'offers': final List<dynamic> qualities}:
        _offer(qualities);
      case {'behind': final num? seconds}:
        _behind = seconds?.toDouble();
        _answerFromPlayer();
      default:
        throw StateError('Unknown event: $event');
    }
  }

  // ── Time ──

  Future<void> _follow(List<Json> events, Json then) async {
    final shows = (then['shows'] as List<dynamic>? ?? []).cast<Json>();
    int tenths(Object? at) {
      final value = ((at! as num) * 10).round();
      if (value < _tenths) throw StateError('$at is in the past');
      return value;
    }

    // Each list is in order, so a time that goes back is a mistake.
    for (final list in [events, shows]) {
      for (var i = 1; i < list.length; i++) {
        if ((list[i]['at'] as num) < (list[i - 1]['at'] as num)) {
          throw StateError('${list[i]} comes after a later one');
        }
      }
    }
    final mentioned = [
      for (final each in [
        ...events,
        ...shows,
        ...(then['asks'] as List<dynamic>? ?? []).cast<Json>(),
      ])
        tenths(each['at']),
      for (final each in then['checks'] as List<dynamic>? ?? []) tenths(each),
      if (then['until'] case final Object until) tenths(until),
    ]..sort();

    final waitingEvents = [...events];
    final waitingShows = [...shows];
    var hadLeft = false;
    for (final moment in {_tenths, ...mentioned}) {
      await _runTo(moment);
      while (waitingEvents.isNotEmpty &&
          tenths(waitingEvents.first['at']) == moment) {
        await _act(waitingEvents.removeAt(0));
        await _tester.pump(Duration.zero);
      }
      final justLeft = _left && !hadLeft;
      hadLeft = _left;
      await _settle();
      if (justLeft) {
        expect(
          _running,
          then['stillWaiting'] ?? <num>[],
          reason: 'timers left',
        );
      }
      while (waitingShows.isNotEmpty &&
          tenths(waitingShows.first['at']) == moment) {
        _check(waitingShows.removeAt(0));
      }
    }
    if (_left) {
      expect(_running, isEmpty, reason: 'timers left at the end');
      expect(video.controller, isNull, reason: 'a player left at the end');
    }
  }

  /// How long each timer that is still running was set for, in seconds. The
  /// player itself takes a tenth of a second to shut down, which isn't a leak.
  List<num> get _running => [
    for (final MapEntry(key: timer, value: wait) in _timers.entries)
      if (timer.isActive && wait >= const Duration(seconds: 1)) wait.inSeconds,
  ];

  /// Runs up to [tenths], leaving what happens at that moment to [_settle].
  Future<void> _runTo(int tenths) async {
    while (_tenths < tenths) {
      _tenths++;
      await _pumpTo(_tenths * 100);
      if (_tenths < tenths) await _settle();
    }
  }

  /// Lets everything due now happen, and writes it down. Times are to the
  /// nearest tenth: a player's view takes 0.01 to be ready.
  Future<void> _settle() async {
    // Most tenths of a second are quiet, and four rounds of each add up.
    for (var i = 0; i < (_tenths <= _busyUntil ? 4 : 1); i++) {
      await _tester.pump(Duration.zero);
      if (!_player.isListening) _greeted = false;
      // Letting go of the player's events ends on the real event loop, and
      // shutting the player down waits for that.
      await _tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }
    await _pumpTo(_tenths * 100 + 15);
    if (!_greeted && _player.isListening && _given['ready'] != false) {
      _greet();
    }
    await _pumpTo(_tenths * 100 + 49);
    if (_writeDown()) _busyUntil = _tenths + 10;
  }

  void _greet() {
    _greeted = true;
    _player.report('isInitialized');
  }

  Future<void> _pumpTo(int milliseconds) async {
    final due = _opened.add(Duration(milliseconds: milliseconds));
    final wait = due.difference(_tester.binding.clock.now());
    if (wait > Duration.zero) await _tester.pump(wait);
  }

  // ── What the app did ──

  void _forget() {
    asks.clear();
    checks.clear();
    _seenCalls = _player.calls.length;
    _seenPipCalls = _app.phone.pip.calls.length;
    _seenRequests = _app.http.requests.length;
    _app.phone.system.haptics.clear();
  }

  /// Returns whether the app did anything.
  bool _writeDown() {
    final before = asks.length + checks.length;
    void ask(String what, [Json details = const {}]) =>
        asks.add({'at': _now, 'ask': what, ...details});

    for (final request in _app.http.requests.skip(_seenRequests)) {
      switch ('${request.uri}'.split('?').first) {
        case _streams:
          checks.add(_now);
        case _permission:
          final signedIn = request.headers.containsKey('Authorization');
          ask('permission', {'as': signedIn ? 'viewer' : 'guest'});
        case _users || _channels:
          break;
        default:
          throw StateError('Unknown request: ${request.uri}');
      }
    }
    _seenRequests = _app.http.requests.length;

    for (final call in _player.calls.skip(_seenCalls)) {
      switch (call.method) {
        case 'load':
          ask('load');
        case 'play':
          ask('play');
        case 'pause':
          ask('pause');
        case 'seekToLiveEdge':
          ask('jump to live');
        case 'setQuality':
          final quality = (call.arguments as Map)['quality'] as Map;
          ask('quality', {'to': quality['label']});
        case 'enterPictureInPicture':
          ask('start picture in picture');
        case 'exitPictureInPicture':
          ask('stop picture in picture');
        case 'enableAutomaticInlinePip':
          ask('allow automatic picture in picture');
        case 'disableAutomaticInlinePip':
          ask('forbid automatic picture in picture');
        case 'dispose':
          ask('shut down');
        // Not listed, as native.md says.
        case 'getLatencyToLive' ||
            'configureForLivePlayback' ||
            'setMediaInfo' ||
            'getAvailableQualities' ||
            // The player package asks these by itself.
            'ensureSurfaceConnected' ||
            'isPictureInPictureAvailable' ||
            'isAirPlayAvailable' ||
            'teardownControllerEventChannel':
          break;
        default:
          throw StateError('Unknown call to the player: ${call.method}');
      }
    }
    _seenCalls = _player.calls.length;

    for (final call in _app.phone.pip.calls.skip(_seenPipCalls)) {
      final arguments = call.arguments as Map?;
      switch (call.method) {
        case 'enterPipMode':
          ask('start picture in picture', {
            'byItselfLater': arguments!['autoEnter'],
          });
        case 'setAutoPipMode':
          ask(
            arguments!['autoEnter'] as bool
                ? 'allow automatic picture in picture'
                : 'forbid automatic picture in picture',
          );
        case 'setIsPlaying':
          ask('window button', {
            'to': arguments!['isPlaying'] as bool ? 'pause' : 'play',
          });
        case 'isAutoPipAvailable' || 'isPipAvailable':
          break;
        default:
          throw StateError('Unknown call to the phone: ${call.method}');
      }
    }
    _seenPipCalls = _app.phone.pip.calls.length;
    return asks.length + checks.length > before;
  }

  // ── What a person sees ──

  void _check(Json expected) {
    final source = _player.callsTo('load').lastOrNull?.arguments as Map?;
    final address = Uri.parse(source?['url'] as String? ?? '');
    // Loading names the stream too, which is all a new player is told.
    final media =
        _player.calls
                .where(
                  (call) =>
                      const {'load', 'setMediaInfo'}.contains(call.method),
                )
                .lastOrNull
                ?.arguments
            as Map?;
    final shown = <String, Object?>{
      'loading': video.loading,
      'paused': video.paused,
      'covered': !video.hasPlayedOnce,
      'controls': video.overlayVisible,
      'error': video.error,
      'title': video.streamInfo?.title,
      'offline': video.offlineChannelInfo != null,
      'player': _player.isListening,
      'quality': video.streamQuality,
      'qualities': video.availableStreamQualities,
      'subscribersOnly': video.restrictedStreamQualities,
      'audioOnly': video.isAudioOnlyMode,
      'latency': video.latency,
      'chatDelay': _app.settings.syncedChatDelay,
      'pictureInPicture': video.isInPipMode,
      'controlsAllowed': _app.settings.showOverlay,
      'pictureAsked': _app.http.requests
          .where((request) => '${request.uri}'.startsWith(_users))
          .length,
      'lockScreen': media?['mediaInfo'],
      'address': '${address.scheme}://${address.host}${address.path}',
      'playsByItself': source?['autoPlay'],
      'setUpForLive': _player.callsTo('configureForLivePlayback').isNotEmpty,
      'signature': address.queryParameters['sig'],
      'headers': source?['headers'],
      'webTokenKept':
          _app.auth.gqlToken != null &&
          _app.phone.secureStorage.values.containsKey('gql_token'),
    };
    _refuseUnknown(expected, {'at', ...shown.keys});
    expect(
      {
        'at': expected['at'],
        for (final key in expected.keys.skip(1)) key: shown[key],
      },
      expected,
      reason: 'what is shown at ${expected['at']}',
    );
  }
}

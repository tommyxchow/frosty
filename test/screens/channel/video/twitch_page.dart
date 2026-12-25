/// Runs the player's scripts for real, on a made-up Twitch page.
///
/// The page is `twitch_page.mjs`. Dart has no way to run a script by itself,
/// so this needs `node`, which `web/` needs too.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../../support/records.dart';
import 'web_player.dart';

/// The program behind every page of a test file. Start it in `setUpAll`.
class TwitchPages {
  TwitchPages._(this._node) {
    _node.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) => _waiting!.complete(jsonDecode(line) as Json));
    _node.stderr.transform(utf8.decoder).listen(_errors.write);
    unawaited(
      _node.exitCode.then((code) {
        _stopped = code;
        final waiting = _waiting;
        if (waiting != null && !waiting.isCompleted) {
          waiting.completeError(StateError('node stopped ($code): $_errors'));
        }
      }),
    );
  }

  static Future<TwitchPages> start() async {
    try {
      return TwitchPages._(
        await Process.start('node', [
          'test/screens/channel/video/twitch_page.mjs',
        ]),
      );
    } on ProcessException catch (e) {
      throw StateError(
        'These tests run scripts with node, from nodejs.org. $e',
      );
    }
  }

  final Process _node;
  final _errors = StringBuffer();
  Completer<Json>? _waiting;
  int? _stopped;

  Future<Json> _ask(Json command) async {
    if (_stopped case final code?) {
      throw StateError('node stopped ($code): $_errors');
    }
    final waiting = _waiting = Completer<Json>();
    _node.stdin.writeln(jsonEncode(command));
    final answer = await waiting.future;
    if (answer['broke'] case final why?) throw StateError('$why');
    return answer;
  }

  Future<void> stop() async {
    await _node.stdin.close();
    await _node.exitCode;
  }
}

/// Joins [player] to a page that runs its scripts: what the app sends goes to
/// the page, what the page says goes to the app, and both share one clock.
class TwitchPage {
  TwitchPage._(this._pages, this._player) {
    _player.page.onScript = _unsent.add;
  }

  /// Opens a page as [given] describes it, and shows it to the app.
  static Future<TwitchPage> open(
    TwitchPages pages,
    WebPlayer player, {
    Json given = const {},
  }) async {
    final page = TwitchPage._(pages, player);
    await page._tell({'open': given});
    await player.load();
    await page._talk();
    return page;
  }

  final TwitchPages _pages;
  final WebPlayer _player;
  final _unsent = <String>[];

  /// What the page posted to the app, like `6.0 Latency: 5s`, in order.
  final said = <String>[];

  /// How the page looks now.
  late Json looks;

  /// Timers still running on the page.
  late int timers;

  int _pageNow = 0;

  Future<void> _tell(Json command) async {
    final answer = (await _player.app.tester.runAsync(
      () => _pages._ask(command),
    ))!;
    if (answer['error'] case final error?) {
      throw TestFailure('A script failed on the page: $error');
    }
    if (answer['uncaught'] case final List<dynamic> errors
        when errors.isNotEmpty) {
      uncaught.addAll(errors.cast());
    }
    looks = answer['looks'] as Json;
    timers = answer['timers'] as int;

    // The page may have stopped early because it had something to say.
    final passed = (answer['now'] as int) - _pageNow;
    _pageNow = answer['now'] as int;
    if (passed > 0) {
      await _player.app.tester.pump(Duration(milliseconds: passed));
    }
    for (final post in (answer['posted'] as List).cast<Json>()) {
      final channel = post['channel'] as String;
      final message = post['message'] as String;
      said.add(
        '${(post['at'] as int) / 1000} '
        '${switch (channel) {
          'VideoPlaying' => 'playing',
          'VideoPause' => 'paused',
          'PipEntered' => 'picture-in-picture started',
          'PipExited' => 'picture-in-picture ended',
          'Latency' => 'latency: $message',
          'StreamQualities' => 'qualities: $message',
          _ => throw ArgumentError(channel),
        }}',
      );
      _player.page.post(channel, message);
    }
  }

  /// Promises the page's scripts left failing, which a real page only logs.
  final uncaught = <String>[];

  /// Passes on everything said in either direction until both fall silent.
  Future<void> _talk() async {
    await _player.settle();
    while (_unsent.isNotEmpty) {
      await _tell({'run': _unsent.removeAt(0)});
      await _player.settle();
    }
  }

  /// Lets [time] pass on both sides.
  Future<void> advance(Duration time) async {
    final end = _pageNow + time.inMilliseconds;
    while (_pageNow < end) {
      // Short steps, so that a script the app sends on its own timer reaches
      // the page close to when it was sent.
      final left = end - _pageNow;
      await _tell({'advance': left < 500 ? left : 500});
      await _talk();
    }
  }

  /// Does one step of a shared case: `after` and `on the page` here, anything
  /// else in [WebPlayer.step].
  Future<void> step(Json step) async {
    for (final MapEntry(key: what, :value) in step.entries) {
      switch (what) {
        case 'after':
          await advance(
            Duration(milliseconds: ((value as num) * 1000).round()),
          );
        case 'on the page':
          await _tell({'do': value});
        case _:
          await _player.step({what: value});
      }
      await _talk();
    }
  }

  /// Checks a case's `then`: `page` is how the page looks, `page says` is what
  /// it posted, `app` is anything [WebPlayer.check] knows.
  void check(Json then) {
    for (final MapEntry(key: what, value: expected) in then.entries) {
      switch (what) {
        case 'page':
          for (final MapEntry(key: part, value: look)
              in (expected as Json).entries) {
            expect(looks[part], look, reason: 'what differs is "$part"');
          }
        case 'page says':
          expect(said, expected);
        case 'timers left on the page':
          expect(timers, expected);
        case 'app':
          _player.check(expected as Json);
        case _:
          throw ArgumentError('Nothing called "$what" to check');
      }
    }
  }
}

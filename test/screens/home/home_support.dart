/// What the home tests share: Twitch's side of a case, and the screen's.
library;

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/channel.dart';
import 'package:frosty/widgets/skeleton_loader.dart';

import '../../support/records.dart';
import '../../support/test_app.dart';

/// Fails on a word in a case that its test can't act on.
Never unknown(Object? word) => throw StateError('No test knows "$word"');

extension HomeServer on TestApp {
  /// Plays the `server` part of a case. Each entry has:
  ///
  /// - `asked`: the request it answers, like `/streams?after=page-2`
  /// - `gives`: names of `streams`, `categories`, `channels` (from a search),
  ///   `followed` (channels, live or not) or `user`, plus `next` when there is
  ///   another page. A record can also be an object with what makes it special.
  ///   `"nonsense"` is an answer that makes no sense.
  /// - `status`: a failure Twitch reports, in place of `gives`
  /// - `offline`: the phone has no connection
  /// - `takes`: seconds until the answer arrives
  ///
  /// A later answer to the same request replaces the earlier one.
  void twitchAnswers(List<dynamic> answers) {
    final all = _answers[this] ??= {};
    for (final answer in answers.cast<Json>()) {
      all[answer['asked'] as String] = answer;
    }
    // A shorter request also matches a longer one, and the last match wins.
    final asked = all.keys.toList()
      ..sort((a, b) => _parameters(a) - _parameters(b));
    for (final each in asked) {
      _answer(Uri.parse(each), all[each]!);
    }
  }

  void _answer(Uri asked, Json answer) {
    final delay = seconds(answer['takes'] as num? ?? 0);
    final url = '$_twitch${asked.path}';
    // Pinned streams are asked for with a ready-made address, since it names
    // the same parameter once per channel.
    final readyMade = asked.path == '/streams' && asked.query.contains('first');
    http.mock.onGet(
      readyMade ? '$url?${asked.query}' : url,
      queryParameters: readyMade ? null : asked.queryParameters,
      (server) {
        if (answer['offline'] == true) {
          server.throws(
            0,
            DioException.connectionError(
              requestOptions: RequestOptions(path: url),
              reason: 'offline',
            ),
            delay: delay,
          );
        } else if (answer['status'] case final int status) {
          server.reply(status, <String, Object>{}, delay: delay);
        } else {
          server.reply(200, _reply(answer['gives']), delay: delay);
        }
      },
    );
  }

  /// The home requests sent so far, like `/streams?after=page-2`. Leaves out
  /// signing in and profile pictures.
  List<String> get asked => [
    for (final request in http.requests)
      if ('${request.uri}'.startsWith(_twitch) &&
          !request.uri.path.startsWith('/helix/users'))
        Uri.decodeQueryComponent('${request.uri}'.substring(_twitch.length)),
  ];
}

const _twitch = 'https://api.twitch.tv/helix';

final _answers = Expando<Map<String, Json>>();

int _parameters(String asked) => Uri.parse(asked).queryParameters.length;

/// A made-up channel's id is its login, so a case can name it.
String idOf(String name) => name.toLowerCase();

final _liveFor = RegExp(r'^-?\d+:\d\d:\d\d$');

/// Icons are letters of a font, in a range set aside for private use.
bool _isIcon(String words) =>
    words.runes.length == 1 && words.runes.single >= 0xE000;

Json _reply(dynamic gives) {
  if (gives == 'nonsense') return {'nonsense': true};
  final given = gives as Json;
  Json named(Object? record) =>
      record is String ? {'name': record} : record! as Json;
  final records = <Json>[
    for (final it in (given['streams'] as List? ?? []).map(named)) stream(it),
    for (final it in (given['categories'] as List? ?? []).map(named))
      {
        ...categoryJson(
          id: idOf(it['name'] as String),
          name: it['name'] as String,
        ),
        'box_art_url': ?it['picture'],
      },
    for (final it in (given['channels'] as List? ?? []).map(named))
      searchedChannel(it),
    for (final it in (given['followed'] as List? ?? []).map(named))
      followedChannel(it),
    if (given['user'] case final String name)
      userJson(id: idOf(name), name: name),
    if (given['channel'] case final String name)
      channelJson(id: idOf(name), name: name),
  ];
  return {
    ...reply(records, cursor: given['next'] as String?),
    'total': records.length,
  };
}

/// A live stream from a case: its `name`, and anything else that matters.
Json stream(Json it) {
  final name = it['name'] as String;
  final json = streamJson(
    userId: idOf(it['login'] as String? ?? name),
    name: name,
    login: it['login'] as String?,
  );
  return {
    ...json,
    'title': ?it['title'],
    'game_name': ?it['category'],
    'viewer_count': ?it['viewers'],
    'thumbnail_url': ?it['picture'],
  };
}

/// A channel from a search, offline unless the case says `live`.
Json searchedChannel(Json it) {
  final name = it['name'] as String;
  final login = it['login'] as String? ?? name.toLowerCase();
  final live = it['live'] as bool? ?? false;
  return {
    'id': idOf(login),
    'broadcaster_login': login,
    'display_name': name,
    'is_live': live,
    'started_at': live ? recordTime : '',
  };
}

Json followedChannel(Json it) {
  final name = it['name'] as String;
  final login = it['login'] as String? ?? name.toLowerCase();
  return {
    'broadcaster_id': idOf(login),
    'broadcaster_login': login,
    'broadcaster_name': name,
    'followed_at': it['followedAt'] ?? recordTime,
  };
}

/// A blocked user, as Twitch lists them.
Json blockedJson(String name) => {
  'user_id': idOf(name),
  'user_login': name.toLowerCase(),
  'display_name': name,
};

Duration seconds(num value) =>
    Duration(microseconds: (value * Duration.microsecondsPerSecond).round());

extension HomeScreen on WidgetTester {
  /// Lets every answer that is due arrive and be shown, without the clock
  /// moving on.
  Future<void> settle() async {
    for (var i = 0; i < 12; i++) {
      await pump(Duration.zero);
    }
  }

  /// Moves the clock on by [time], then settles.
  Future<void> after(num time) async {
    await pump(seconds(time));
    await settle();
  }

  /// Everything written on the screen, in reading order of the page, without
  /// how long a stream has been live, since that follows the real clock.
  List<String> get shownText => [
    for (final text in widgetList<RichText>(find.byType(RichText)))
      if (text.text.toPlainText() case final words
          when words.trim().isNotEmpty &&
              !_isIcon(words) &&
              !_liveFor.hasMatch(words))
        words,
  ];

  /// How long streams on the screen have been live, like `1:02:03`.
  Finder get liveFor => find.textContaining(_liveFor);

  /// Whether gray rows stand in for rows that are loading. They have no text,
  /// label or key to find them by.
  bool get showsLoadingRows => any(
    find.byWidgetPredicate(
      (widget) =>
          widget is StreamCardSkeletonLoader ||
          widget is LargeStreamCardSkeletonLoader ||
          widget is ChannelSkeletonLoader ||
          widget is CategorySkeletonLoader,
    ),
  );

  /// Taps [target] and waits for what it opens to slide in.
  Future<void> tapAndWait(Finder target) async {
    await tap(target);
    await slideIn();
  }

  /// Holds [target] and waits for what it opens to slide in.
  Future<void> holdAndWait(Finder target) async {
    await longPress(target);
    await slideIn();
  }

  /// Waits for a page, a sheet or a message to slide in or out.
  Future<void> slideIn() async {
    // The first frame only starts the animation.
    await pump();
    await after(1);
  }

  /// Pulls the page down to reload it.
  Future<void> pullDown() async {
    await fling(find.byType(Scrollable).first, const Offset(0, 400), 1000);
    // The spinner settles in place, then asks, then goes away.
    for (var i = 0; i < 4; i++) {
      await slideIn();
    }
  }

  /// Scrolls down bit by bit until [row] is about to come into view, checking
  /// that [stillTrue] holds until then.
  Future<void> scrollToward(String row, void Function() stillTrue) async {
    final list = find.byType(Scrollable).first;
    while (!any(find.text(row, skipOffstage: false))) {
      stillTrue();
      await drag(list, const Offset(0, -50));
      await settle();
    }
  }

  /// The channel that is open, if one is.
  ({String id, String login, String name})? get openChannel {
    final open = widgetList<VideoChat>(find.byType(VideoChat));
    if (open.isEmpty) return null;
    final VideoChat(:userId, :userLogin, :userName) = open.single;
    return (id: userId, login: userLogin, name: userName);
  }
}

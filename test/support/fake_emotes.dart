/// Emote and badge servers whose answers a shared case can spell out in names.
///
/// A case says who offers what, like `{"bttv channel": ["treeWave"]}`, and
/// reads back who won, like `{"treeWave": "bttv channel"}`.
library;

import 'package:dio/dio.dart';
import 'package:frosty/models/badges.dart';
import 'package:frosty/models/emotes.dart';

import 'fake_http.dart';
import 'records.dart';

const _helix = 'https://api.twitch.tv/helix/chat';
const _bttv = 'https://api.betterttv.net/3/cached';
const _ffz = 'https://api.frankerfacez.com/v1';
const _sevenTV = 'https://7tv.io/v3';

/// Every list the app asks for. `bttv channel` answers `bttv shared` too.
const _urls = {
  'twitch global': '$_helix/emotes/global',
  'twitch channel': '$_helix/emotes',
  '7tv global': '$_sevenTV/emote-sets/global',
  '7tv channel': '$_sevenTV/users/twitch/',
  'bttv global': '$_bttv/emotes/global',
  'bttv channel': '$_bttv/users/twitch/',
  'ffz global': '$_ffz/set/global',
  'ffz channel': '$_ffz/room/id/',
  'twitch global badges': '$_helix/badges/global',
  'twitch channel badges': '$_helix/badges',
  'bttv badges': '$_bttv/badges',
  'ffz badges': '$_ffz/badges/ids',
};

const _types = {
  'twitch global': EmoteType.twitchGlobal,
  'twitch channel': EmoteType.twitchChannel,
  'twitch bits': EmoteType.twitchBits,
  'twitch follower': EmoteType.twitchFollower,
  'twitch sub': EmoteType.twitchSub,
  'twitch unlocked': EmoteType.twitchUnlocked,
  '7tv global': EmoteType.sevenTVGlobal,
  '7tv channel': EmoteType.sevenTVChannel,
  'bttv global': EmoteType.bttvGlobal,
  'bttv channel': EmoteType.bttvChannel,
  'bttv shared': EmoteType.bttvShared,
  'ffz global': EmoteType.ffzGlobal,
  'ffz channel': EmoteType.ffzChannel,
};

/// An emote written as `7tv channel: treeWave`.
Emote emoteFrom(String text) {
  final [from, name] = text.split(': ');
  return emote(name: name, type: _types[from]!);
}

String describe(Emote emote) => '${sourceOf(emote)}: ${emote.name}';

String sourceOf(Emote emote) =>
    _types.entries.singleWhere((entry) => entry.value == emote.type).key;

/// Who each emote or badge comes from, in the order the app holds them.
Map<String, String> sources(Map<String, Emote> emotes) =>
    emotes.map((name, emote) => MapEntry(name, sourceOf(emote)));

/// A made-up badge is titled after the list it came from.
Map<String, String> badgeSources(Map<String, ChatBadge> badges) =>
    badges.map((key, badge) => MapEntry(key, badge.name));

/// Makes the servers offer [offered] to the channel [channelId], and nothing
/// else. Lists in [down] answer with an error, and those in [slow] after that
/// many seconds. A Twitch badge is titled after its list, or [badgeTitle].
///
/// An emote is its name, or `{"name": "SnowHat", "overlay": true}` for one that
/// is drawn on top of the emote before it. Twitch's can have a `type` and an
/// `owner`, and 7TV's a `realName` that the channel changed.
void offer(
  FakeHttp http,
  Map<String, dynamic> offered, {
  String channelId = '2002',
  List<dynamic> down = const [],
  Map<String, dynamic> slow = const {},
  String? badgeTitle,
}) {
  final unknown = {
    ...offered.keys,
    ...down,
    ...slow.keys,
  }.difference({..._urls.keys, 'bttv shared'});
  if (unknown.isNotEmpty) throw ArgumentError('No server has $unknown');

  List<String> names(String list) => [...?offered[list] as List?];
  List<Json> emotes(String list, Json Function(Json) asSent) => [
    for (final it in offered[list] as List? ?? const [])
      asSent(it is String ? {'name': it} : it as Json),
  ];
  Object answer(String list) => switch (list) {
    'twitch global' || 'twitch channel' => reply(emotes(list, twitchEmote)),
    '7tv global' => {'emotes': emotes(list, sevenTVEmote)},
    '7tv channel' => {
      'emote_set': {
        'id': 'set-of-$channelId',
        'emotes': emotes(list, sevenTVEmote),
      },
    },
    'bttv global' => emotes(list, bttvEmote),
    'bttv channel' => {
      'channelEmotes': emotes(list, bttvEmote),
      'sharedEmotes': emotes('bttv shared', bttvEmote),
    },
    'ffz global' => {
      'default_sets': [3],
      'sets': {
        '3': {'emoticons': emotes(list, ffzEmote)},
      },
    },
    'ffz channel' => {
      'room': {'set': 1},
      'sets': {
        '1': {'emoticons': emotes(list, ffzEmote)},
      },
    },
    'twitch global badges' || 'twitch channel badges' => reply([
      for (final key in names(list))
        _twitchBadge(key, title: badgeTitle ?? list),
    ]),
    'bttv badges' => [
      for (final userId in names(list))
        {
          'providerId': userId,
          'badge': {'description': list, 'svg': 'https://example.com/b.svg'},
        },
    ],
    'ffz badges' => {
      'badges': [
        {
          'id': 1,
          'title': list,
          'color': '#1E90FF',
          'urls': {
            for (final size in ['1', '2', '4']) size: 'https://$size',
          },
        },
      ],
      'users': {'1': names(list).map(int.parse).toList()},
    },
    _ => throw StateError(list),
  };

  _urls.forEach((list, url) {
    http.mock.onGet(
      url.endsWith('/') ? '$url$channelId' : url,
      queryParameters: url == '$_helix/emotes' || url == '$_helix/badges'
          ? {'broadcaster_id': channelId}
          : null,
      (server) => server.reply(
        down.contains(list) ? 500 : 200,
        down.contains(list) ? {'message': 'Down'} : answer(list),
        delay: switch (slow[list]) {
          final num seconds => Duration(milliseconds: (seconds * 1000).round()),
          _ => null,
        },
      ),
    );
  });
}

const sharedChatUrl = 'https://api.twitch.tv/helix/shared_chat/session';

/// Makes Twitch say that the channels with [channelIds] share one chat, or that
/// nobody does when it is empty. With [askedFor], only that channel's question
/// gets this answer.
void answerSharedChat(
  FakeHttp http,
  List<String> channelIds, {
  String? askedFor,
  int seconds = 0,
}) {
  http.mock.onGet(
    sharedChatUrl,
    queryParameters: askedFor == null ? null : {'broadcaster_id': askedFor},
    (server) => server.reply(
      200,
      reply([
        if (channelIds.isNotEmpty)
          {
            'session_id': 'session-1',
            'host_broadcaster_id': channelIds.first,
            'participants': [
              for (final id in channelIds) {'broadcaster_id': id},
            ],
            'created_at': recordTime,
            'updated_at': recordTime,
          },
      ]),
      delay: Duration(seconds: seconds),
    ),
  );
}

/// Makes Twitch answer for each of the person's own emote sets, by set id.
void answerEmoteSets(FakeHttp http, Map<String, List<Json>> sets) {
  sets.forEach((id, emotes) {
    http.mock.onGet(
      'https://api.twitch.tv/helix/chat/emotes/set',
      queryParameters: {'emote_set_id': id},
      (server) => server.reply(200, reply(emotes.map(twitchEmote).toList())),
    );
  });
}

/// Like [answerEmoteSets], with [sets] as a case spells them out and [owners]
/// as the channels behind them by id. A set or owner that is missing is one
/// Twitch doesn't know.
void answerOwnedEmoteSets(
  FakeHttp http,
  Map<String, dynamic> sets,
  Map<String, dynamic> owners,
) {
  answerEmoteSets(http, {
    for (final MapEntry(key: id, value: set) in sets.entries)
      id: [
        for (final name in set['emotes'])
          {'name': name, 'type': set['type'], 'owner': set['owner']},
      ],
  });
  http.mock.onGet(
    'https://api.twitch.tv/helix/users',
    (server) => server.reply(200, reply([])),
  );
  owners.forEach((id, name) {
    http.mock.onGet(
      'https://api.twitch.tv/helix/users',
      queryParameters: {'id': id},
      (server) => server.reply(200, reply([userJson(id: id, name: name)])),
    );
  });
}

const userEmotesUrl = 'https://api.twitch.tv/helix/chat/emotes/user';

/// Makes Twitch list every emote Willow, id 9001, may use, one entry of [pages]
/// at a time, and what she may use in each channel for following it. Pages in
/// [down] answer with an error, and `'1002'` in it does that for the channel.
void answerUserEmotes(
  FakeHttp http, {
  List<List<Json>> pages = const [[]],
  Map<String, List<Json>> following = const {},
  List<Object> down = const [],
}) {
  void answer(
    Json query,
    List<Json> emotes, {
    required bool isDown,
    int? next,
  }) {
    http.mock.onGet(
      userEmotesUrl,
      queryParameters: {'user_id': '9001', ...query},
      (server) => server.reply(
        isDown ? 500 : 200,
        isDown
            ? {'message': 'Down'}
            : reply(
                emotes.map(twitchEmote).toList(),
                cursor: next == null ? null : 'page-$next',
              ),
      ),
    );
  }

  for (final (index, page) in pages.indexed) {
    answer(
      {if (index > 0) 'after': 'page-$index'},
      page,
      isDown: down.contains(index + 1),
      next: index + 1 < pages.length ? index + 1 : null,
    );
  }
  following.forEach((channelId, emotes) {
    answer(
      {'broadcaster_id': channelId},
      emotes,
      isDown: down.contains(channelId),
      next: 1,
    );
  });
}

/// The lists the app asked for, in name order, once per request.
List<String> asked(Iterable<RequestOptions> requests) => [
  for (final request in requests)
    for (final MapEntry(key: list, value: url) in _urls.entries)
      if (url.endsWith('/')
          ? request.path.startsWith(url)
          : request.path == url)
        list,
]..sort();

// ── One emote, as each server sends it ──
//
// Its id is its name unless it has an `id` of its own.

Json twitchEmote(Json it) => {
  'id': it['id'] ?? it['name'],
  'name': it['name'],
  'emote_type': it['type'],
  'owner_id': it['owner'],
};

Json bttvEmote(Json it) => {'id': it['id'] ?? it['name'], 'code': it['name']};

Json ffzEmote(Json it) => {
  'name': it['name'],
  'width': 28,
  'height': 28,
  'owner': {'display_name': 'Juniper', 'name': 'juniper'},
  'urls': {
    for (final size in ['1', '4'])
      size: 'https://cdn.frankerfacez.com/emote/${it['name']}/$size',
  },
};

Json sevenTVEmote(Json it) => {
  'id': it['id'] ?? it['name'],
  'name': it['name'],
  'data': {
    'id': it['id'] ?? it['name'],
    'name': it['realName'] ?? it['name'],
    'flags': it['overlay'] == true ? 256 : 0,
    'owner': {'username': 'juniper', 'display_name': 'Juniper'},
    'host': {
      'url': '//cdn.7tv.app/emote/${it['name']}',
      'files': [
        {'name': '1x.webp', 'width': 28, 'height': 28, 'format': 'WEBP'},
      ],
    },
  },
};

Json _twitchBadge(String key, {required String title}) {
  final [set, version] = key.split('/');
  return {
    'set_id': set,
    'versions': [
      {
        'id': version,
        'title': title,
        'description': title,
        for (final size in ['1x', '2x', '4x'])
          'image_url_$size': 'https://example.com/$set-$size.png',
      },
    ],
  };
}

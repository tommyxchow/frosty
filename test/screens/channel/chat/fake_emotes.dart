/// Emote and badge servers whose answers a shared case can spell out in names.
///
/// A case says who offers what, like `{"bttv channel": ["treeWave"]}`, and
/// reads back who won, like `{"treeWave": "bttv channel"}`.
library;

import 'package:dio/dio.dart';
import 'package:frosty/models/badges.dart';
import 'package:frosty/models/emotes.dart';

import '../../../support/fake_http.dart';
import '../../../support/records.dart';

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
  Object answer(String list) => switch (list) {
    'twitch global' || 'twitch channel' => reply([
      for (final name in names(list)) {'id': name, 'name': name},
    ]),
    '7tv global' => {'emotes': names(list).map(_sevenTVEmote).toList()},
    '7tv channel' => {
      'emote_set': {
        'id': 'set-of-$channelId',
        'emotes': names(list).map(_sevenTVEmote).toList(),
      },
    },
    'bttv global' => names(list).map(_bttvEmote).toList(),
    'bttv channel' => {
      'channelEmotes': names(list).map(_bttvEmote).toList(),
      'sharedEmotes': names('bttv shared').map(_bttvEmote).toList(),
    },
    'ffz global' => {
      'default_sets': [3],
      'sets': {
        '3': {'emoticons': names(list).map(_ffzEmote).toList()},
      },
    },
    'ffz channel' => {
      'room': {'set': 1},
      'sets': {
        '1': {'emoticons': names(list).map(_ffzEmote).toList()},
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

/// Makes Twitch say that the channels with [channelIds] share one chat, or that
/// nobody does when it is empty.
void answerSharedChat(
  FakeHttp http,
  List<String> channelIds, {
  int seconds = 0,
}) {
  http.mock.onGet(
    'https://api.twitch.tv/helix/shared_chat/session',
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

/// [sets] are Twitch's emote sets by id, and [owners] the channels behind them
/// by id. A set or owner that is missing is one Twitch doesn't know.
void answerEmoteSets(
  FakeHttp http,
  Map<String, dynamic> sets,
  Map<String, dynamic> owners,
) {
  sets.forEach((id, set) {
    http.mock.onGet(
      'https://api.twitch.tv/helix/chat/emotes/set',
      queryParameters: {'emote_set_id': id},
      (server) => server.reply(
        200,
        reply([
          for (final name in set['emotes'])
            {
              'id': name,
              'name': name,
              'emote_type': set['type'],
              'owner_id': set['owner'],
            },
        ]),
      ),
    );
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

/// The lists the app asked for, in name order, once per request.
List<String> asked(Iterable<RequestOptions> requests) => [
  for (final request in requests)
    for (final MapEntry(key: list, value: url) in _urls.entries)
      if (url.endsWith('/')
          ? request.path.startsWith(url)
          : request.path == url)
        list,
]..sort();

Json _bttvEmote(String name) => {'id': name, 'code': name};

Json _ffzEmote(String name) => {
  'name': name,
  'width': 32,
  'height': 32,
  'owner': {'display_name': 'Rowan', 'name': 'rowan'},
  'urls': {'1': 'https://example.com/$name.png'},
};

Json _sevenTVEmote(String name) => {
  'id': name,
  'name': name,
  'data': {
    'id': name,
    'name': name,
    'flags': 0,
    'host': {
      'url': '//example.com/$name',
      'files': [
        {'name': '4x.webp', 'width': 32, 'height': 32, 'format': 'WEBP'},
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

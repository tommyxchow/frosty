/// Made-up records. Each has sensible values, so a test names only the ones it
/// is about.
///
/// The ones Twitch sends are its JSON, ready to be a reply or to be parsed.
library;

import 'package:frosty/models/badges.dart';
import 'package:frosty/models/emotes.dart';

typedef Json = Map<String, dynamic>;

/// The moment every made-up record happens.
const recordTime = '2026-01-01T12:00:00Z';

/// Wraps [records] the way Twitch replies with a list.
Json reply(List<Json> records, {String? cursor}) => {
  'data': records,
  'pagination': <String, String>{'cursor': ?cursor},
};

Json userJson({String id = '1001', String name = 'Rowan', String? login}) => {
  'id': id,
  'login': login ?? name.toLowerCase(),
  'display_name': name,
  'profile_image_url': 'https://example.com/$id.png',
};

/// A live stream. [gameId] and [game] are its category.
Json streamJson({
  String userId = '1001',
  String name = 'Rowan',
  String? login,
  String title = 'Planting a tree',
  String gameId = '501',
  String game = 'Gardening',
  int viewers = 1234,
  String startedAt = recordTime,
}) => {
  'user_id': userId,
  'user_login': login ?? name.toLowerCase(),
  'user_name': name,
  'game_id': gameId,
  'game_name': game,
  'title': title,
  'viewer_count': viewers,
  'started_at': startedAt,
  'thumbnail_url': 'https://example.com/$userId-{width}x{height}.jpg',
};

/// A channel, live or not.
Json channelJson({
  String id = '1001',
  String name = 'Rowan',
  String? login,
  String title = 'Planting a tree',
  String gameId = '501',
  String game = 'Gardening',
}) => {
  'broadcaster_id': id,
  'broadcaster_login': login ?? name.toLowerCase(),
  'broadcaster_name': name,
  'broadcaster_language': 'en',
  'title': title,
  'game_id': gameId,
  'game_name': game,
};

Json categoryJson({String id = '501', String name = 'Gardening'}) => {
  'id': id,
  'name': name,
  'box_art_url': 'https://example.com/$id-{width}x{height}.jpg',
};

Emote emote({
  String name = 'treeWave',
  EmoteType type = EmoteType.twitchGlobal,
  bool zeroWidth = false,
}) => Emote(
  name: name,
  url: 'https://example.com/$name.webp',
  type: type,
  zeroWidth: zeroWidth,
);

ChatBadge badge({
  String name = 'Moderator',
  BadgeType type = BadgeType.twitch,
}) => ChatBadge(name: name, url: 'https://example.com/$name.png', type: type);

/// One chat message as Twitch sends it. [tags] adds to the usual tags or
/// replaces them, like `{'mod': '1'}`.
String chatLine(
  String text, {
  String from = 'Rowan',
  String channel = 'mapletree',
  String id = 'message-1',
  Map<String, String> tags = const {},
}) {
  final login = from.toLowerCase();
  final allTags = {
    'badge-info': '',
    'badges': '',
    'color': '#1E90FF',
    'display-name': from,
    'emotes': '',
    'id': id,
    'mod': '0',
    'room-id': '2002',
    'subscriber': '0',
    'tmi-sent-ts': '${DateTime.parse(recordTime).millisecondsSinceEpoch}',
    'user-id': '1001',
    ...tags,
  };
  final joined = [
    for (final MapEntry(:key, :value) in allTags.entries) '$key=$value',
  ].join(';');
  return '@$joined :$login!$login@$login.tmi.twitch.tv '
      'PRIVMSG #$channel :$text';
}

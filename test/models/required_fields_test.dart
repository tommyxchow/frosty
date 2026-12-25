/// Which fields of a server's reply the app can't do without.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/badges.dart';
import 'package:frosty/models/category.dart';
import 'package:frosty/models/channel.dart';
import 'package:frosty/models/emotes.dart';
import 'package:frosty/models/events.dart';
import 'package:frosty/models/followed_channel.dart';
import 'package:frosty/models/playback_access_token.dart';
import 'package:frosty/models/shared_chat_session.dart';
import 'package:frosty/models/stream.dart';
import 'package:frosty/models/user.dart';

import '../support/cases.dart';
import '../support/records.dart';

const _readers = <String, Object Function(Json reply)>{
  'user': UserTwitch.fromJson,
  'blocked user': UserBlockedTwitch.fromJson,
  'streams': StreamsTwitch.fromJson,
  'channel': Channel.fromJson,
  'found channel': ChannelQuery.fromJson,
  'followed channels': FollowedChannels.fromJson,
  'categories': CategoriesTwitch.fromJson,
  'shared chat': SharedChatSession.fromJson,
  'Twitch emote': EmoteTwitch.fromJson,
  'BTTV emote': EmoteBTTV.fromJson,
  'BTTV channel': EmoteBTTVChannel.fromJson,
  'FFZ emote': EmoteFFZ.fromJson,
  '7TV emote': Emote7TV.fromJson,
  'Twitch badge': BadgeInfoTwitch.fromJson,
  'BTTV badge': BadgeInfoBTTV.fromJson,
  'FFZ badge': BadgeInfoFFZ.fromJson,
  'FFZ room': RoomFFZ.fromJson,
  '7TV event': SevenTVEvent.fromJson,
  'saved emote': Emote.fromJson,
  'stream token': PlaybackAccessToken.fromGqlResponse,
};

bool _canRead(String record, Json reply) {
  final read = _readers[record]!;
  try {
    read(reply);
    return true;
  } catch (_) {
    return false;
  }
}

/// A copy of [reply] where the field at [path], like `data.0.title`, is null
/// or gone.
Json _without(Json reply, String path, {required bool asNull}) {
  final copy = jsonDecode(jsonEncode(reply)) as Json;
  final steps = path.split('.');
  dynamic parent = copy;
  for (final step in steps.take(steps.length - 1)) {
    parent = parent is List ? parent[int.parse(step)] : parent[step];
  }
  final fields = parent as Json;
  if (!fields.containsKey(steps.last)) {
    throw ArgumentError('The reply has no $path to take away');
  }
  if (asNull) {
    fields[steps.last] = null;
  } else {
    fields.remove(steps.last);
  }
  return copy;
}

void main() {
  runCases('records/required-fields', (c) {
    final record = c.given['record'] as String;
    final reply = c.given['reply'] as Json;
    expect(_canRead(record, reply), isTrue, reason: 'the whole reply');

    for (final (needed, paths) in [
      (true, c.then['required']),
      (false, c.then['optional']),
    ]) {
      for (final String path in paths) {
        for (final asNull in [true, false]) {
          expect(
            _canRead(record, _without(reply, path, asNull: asNull)),
            !needed,
            reason: '$path ${asNull ? 'is null' : 'is missing'}',
          );
        }
      }
    }
  });

  runCases('records/wrong-types', (c) {
    expect(_canRead(c.given['record'], c.given['reply']), c.then['readable']);
  });
}

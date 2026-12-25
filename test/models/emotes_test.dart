import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/emotes.dart';

import '../support/cases.dart';
import '../support/records.dart';

Emote _read(String service, Json reply, EmoteType type) => switch (service) {
  'Twitch' => Emote.fromTwitch(EmoteTwitch.fromJson(reply), type),
  'BTTV' => Emote.fromBTTV(EmoteBTTV.fromJson(reply), type),
  'FFZ' => Emote.fromFFZ(EmoteFFZ.fromJson(reply), type),
  '7TV' => Emote.from7TV(Emote7TV.fromJson(reply), type),
  _ => throw ArgumentError('No emotes come from $service'),
};

void main() {
  runCases('records/emotes', (c) {
    final type = EmoteType.values.byName(c.given['kind']);
    final emote = _read(c.given['service'], c.given['reply'], type);
    expect(emote.type, type);
    expect({
      'name': emote.name,
      'firstName': emote.realName,
      'image': emote.url,
      'width': emote.width,
      'height': emote.height,
      'zeroWidth': emote.zeroWidth,
      'makerName': emote.ownerDisplayName,
      'makerLogin': emote.ownerUsername,
      'ownerId': emote.ownerId,
    }, c.then);
  });

  runCases('records/bttv-zero-width', (c) {
    expect([
      for (final String code in c.given['codes'])
        if (_read('BTTV', {
          'id': 'abc123',
          'code': code,
        }, EmoteType.bttvGlobal).zeroWidth)
          code,
    ], c.then['zeroWidth']);
  });

  runCases('records/ffz-rooms', (c) {
    List<String?>? pictures(ImagesFFZ? images) =>
        images == null ? null : [images.url1x, images.url2x, images.url4x];

    final room = RoomFFZ.fromJson(c.given['reply']);
    expect({
      'emoteSet': room.set,
      'vipBadge': pictures(room.vipBadge),
      'moderatorBadge': pictures(room.modUrls),
    }, c.then);
  });

  runCases('records/saved-emotes', (c) {
    final expected = c.then['savedAgain'];
    if (expected == null) {
      expect(() => Emote.fromJson(c.given['saved']), throwsArgumentError);
    } else {
      final emote = Emote.fromJson(c.given['saved']);
      // The same call that saves the recent emotes.
      expect(jsonDecode(jsonEncode(emote)), expected);
    }
  });

  runCases('records/emote-kinds', (c) {
    final emote = Emote.fromJson({
      'name': 'treeWave',
      'zeroWidth': false,
      'url': 'https://example.com/treeWave.webp',
      'type': c.given['saved'],
    });
    expect('${emote.type}', c.then['label']);
  });
}

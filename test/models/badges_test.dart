import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/badges.dart';

import '../support/cases.dart';

void main() {
  runCases('records/badges', (c) {
    final reply = c.given['reply'];
    final badge = switch (c.given['service']) {
      'Twitch' => ChatBadge.fromTwitch(BadgeInfoTwitch.fromJson(reply)),
      'BTTV' => ChatBadge.fromBTTV(BadgeInfoBTTV.fromJson(reply)),
      'FFZ' => ChatBadge.fromFFZ(BadgeInfoFFZ.fromJson(reply)),
      final service => throw ArgumentError('No badges come from $service'),
    };
    expect({
      'name': badge.name,
      'image': badge.url,
      'color': badge.color,
      'label': '${badge.type}',
    }, c.then);
  });
}

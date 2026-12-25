import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/followed_channel.dart';

import '../support/cases.dart';

void main() {
  runCases('records/followed-channels', (c) {
    final page = FollowedChannels.fromJson(c.given['reply']);
    expect({
      'channels': [
        for (final channel in page.data)
          {
            'id': channel.broadcasterId,
            'login': channel.broadcasterLogin,
            'displayName': channel.broadcasterName,
            'followedAt': channel.followedAt!
                .toUtc()
                .toIso8601String()
                .replaceFirst('.000Z', 'Z'),
          },
      ],
      'nextPage': page.pagination['cursor'],
      'total': page.total,
    }, c.then);
  });
}

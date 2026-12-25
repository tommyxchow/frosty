import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/channel.dart';

import '../support/cases.dart';

void main() {
  runCases('records/channels', (c) {
    final channel = Channel.fromJson(c.given['reply']);
    expect({
      'id': channel.broadcasterId,
      'login': channel.broadcasterLogin,
      'displayName': channel.broadcasterName,
      'language': channel.broadcasterLanguage,
      'title': channel.title,
      'categoryId': channel.gameId,
      'category': channel.gameName,
    }, c.then);
  });

  runCases('records/channel-search', (c) {
    final channel = ChannelQuery.fromJson(c.given['reply']);
    expect({
      'id': channel.id,
      'login': channel.broadcasterLogin,
      'displayName': channel.displayName,
      'live': channel.isLive,
      'startedAt': channel.startedAt,
    }, c.then);
  });
}

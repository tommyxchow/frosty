import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/shared_chat_session.dart';

import '../support/cases.dart';

void main() {
  runCases('records/shared-chats', (c) {
    final session = SharedChatSession.fromJson(c.given['reply']);
    expect({
      'id': session.sessionId,
      'hostId': session.hostBroadcasterId,
      'channelIds': [
        for (final participant in session.participants)
          participant.broadcasterId,
      ],
      'createdAt': session.createdAt,
      'updatedAt': session.updatedAt,
    }, c.then);
  });
}

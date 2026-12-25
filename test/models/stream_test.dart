import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/stream.dart';

import '../support/cases.dart';

void main() {
  runCases('records/streams', (c) {
    final page = StreamsTwitch.fromJson(c.given['reply']);
    expect({
      'streams': [
        for (final stream in page.data)
          {
            'userId': stream.userId,
            'login': stream.userLogin,
            'displayName': stream.userName,
            'categoryId': stream.gameId,
            'category': stream.gameName,
            'title': stream.title,
            'viewers': stream.viewerCount,
            'startedAt': stream.startedAt,
            'thumbnail': stream.thumbnailUrl,
          },
      ],
      'nextPage': page.pagination['cursor'],
    }, c.then);
  });
}

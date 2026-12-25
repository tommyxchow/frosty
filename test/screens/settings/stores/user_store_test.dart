import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';

import '../../../support/cases.dart';
import '../../../support/records.dart';
import '../../../support/test_app.dart';

const _moderation = 'https://api.twitch.tv/helix/moderation';

void main() {
  runWidgetCases('sign-in/moderating', (tester, c) async {
    await withApp(tester, (app) async {
      if (c.given['signedIn'] == true) {
        await app.signIn(
          moderator: c.given['moderatorTools'] as bool,
          moderates: [...c.given['moderates'] as List],
        );
      }
      app.http.mock
        ..onDelete('$_moderation/chat', (server) => server.reply(204, null))
        ..onDelete('$_moderation/bans', (server) => server.reply(204, null))
        ..onPost(
          '$_moderation/bans',
          (server) => server.reply(
            200,
            reply([
              {'user_id': '1001'},
            ]),
          ),
          data: Matchers.any,
        );
      app.http.requests.clear();

      final user = app.auth.user;
      final channel = c.given['channel'] as String;
      final worked = <bool>[];
      for (final step in c.when.cast<Json>()) {
        final act = switch (step) {
          {'person': 'deletes', 'message': final String id} =>
            user.deleteMessage(broadcasterId: channel, messageId: id),
          {'person': 'times out' || 'bans', 'user': final String id} =>
            user.banOrTimeoutUser(
              broadcasterId: channel,
              userIdToBan: id,
              duration: step['for'] as int?,
              reason: step['because'] as String?,
            ),
          {'person': 'lifts the ban on', 'user': final String id} =>
            user.unbanUser(broadcasterId: channel, userIdToUnban: id),
          {'app': 'checks who moderates'} => user.refreshModeratedChannels(),
          {'twitch': 'makes them a moderator of', 'channel': final String id} =>
            Future.sync(
              () => app.http.mock.onGet(
                '$_moderation/channels',
                (server) => server.reply(
                  200,
                  reply([
                    {'broadcaster_id': id},
                  ]),
                ),
              ),
            ),
          _ => throw ArgumentError('Unknown step $step'),
        };
        final Object? result = await tester.pumpThrough<Object?>(act);
        if (result is bool) worked.add(result);
      }

      expect(
        c.then.keys,
        everyElement(isIn(['isModerator', 'mayModerate', 'worked', 'asked'])),
      );
      expect(user.isModerator(channel), c.then['isModerator']);
      expect(user.canModerate(channel), c.then['mayModerate']);
      if (c.then['worked'] case final expected?) expect(worked, expected);
      if (c.then['asked'] case final expected?) {
        expect([
          for (final request in app.http.requests)
            {
              'request': '${request.method} ${request.uri}',
              'body': ?request.data,
            },
        ], expected);
      }
    });
  });

  testWidgets('the channels loaded before a page fails count as well', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await app.signIn(moderator: true, moderates: ['2001']);
      app.http.mock
        ..onGet(
          '$_moderation/channels',
          queryParameters: {
            'user_id': app.auth.user.details!.id,
            'first': '100',
          },
          (server) => server.reply(200, {
            'data': [
              {'broadcaster_id': '2002'},
            ],
            'pagination': {'cursor': 'FAKE-CURSOR-2'},
          }),
        )
        ..onGet(
          '$_moderation/channels',
          queryParameters: {
            'user_id': app.auth.user.details!.id,
            'first': '100',
            'after': 'FAKE-CURSOR-2',
          },
          (server) => server.reply(503, {'message': 'Try later'}),
        );
      await tester.runAsync(app.auth.user.refreshModeratedChannels);

      expect(app.auth.user.isModerator('2002'), isTrue);
      // It could be on the page that failed.
      expect(app.auth.user.isModerator('2001'), isTrue);
    });
  });
}

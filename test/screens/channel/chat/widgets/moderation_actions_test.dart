import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/chat/widgets/moderation_actions.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';

import '../chat_screen.dart';

const _bansUrl = 'https://api.twitch.tv/helix/moderation/bans';
const _enable = 'Turn on moderator tools';
const _letBackIn = 'Remove ban or timeout';

const _why =
    'Twitch asks if Frosty may delete messages, and time out and ban users.';

/// What the open menu offers a moderator, in order.
List<String> _offered() =>
    linesIn(find.byType(ModerationActions))..remove(_why);

/// Twitch removing Rowan, for some seconds or for good.
String _removed([int? seconds]) =>
    '@${seconds == null ? '' : 'ban-duration=$seconds;'}target-user-id=1001 '
    ':tmi.twitch.tv CLEARCHAT #mapletree :rowan';

void main() {
  runWidgetCases('chat-screen/moderation_offers', (tester, c) async {
    final given = c.given as Json;
    final me = given['signedInAs'];
    await withChat(
      tester,
      signedIn: given['signedIn'] != false,
      signedInAs: me == null ? null : userJson(id: me, name: 'MapleTree'),
      moderator: given['toolsAllowed'] == true,
      moderates: [...?given['moderates'] as List?],
      (screen) async {
        await screen.receive([
          if (given['signedIn'] != false)
            userState(mod: given['badge'] == true),
          chatLine('Good morning'),
          if (given['removed'] case final Json removed)
            _removed(removed['seconds']),
        ]);
        if (given['from'] == 'person') {
          await screen.openPersonMenu('Rowan');
          expect(find.text('Report Rowan'), findsOneWidget);
        } else {
          await screen.longPress(screen.messageFinders.last);
          expect(find.text('Copy message'), findsOneWidget);
        }
        expect({'offers': _offered()}, c.then);
      },
    );
  });

  runWidgetCases('chat-screen/moderation_actions', (tester, c) async {
    final String tapped = c.given['tapped'];
    final Json answer = c.given['answer'];
    await withChat(tester, moderator: true, moderates: ['2002'], (
      screen,
    ) async {
      final mock = screen.app.http.mock;
      for (final url in [
        _bansUrl,
        'https://api.twitch.tv/helix/moderation/chat',
      ]) {
        mock
          ..onPost(
            url,
            data: Matchers.any,
            (server) => server.reply(answer['status'], answer['body']),
          )
          ..onDelete(
            url,
            (server) => server.reply(answer['status'], answer['body']),
          );
      }
      await screen.receive([
        chatLine('Good morning'),
        if (tapped == _letBackIn) _removed(600),
      ]);
      await screen.longPress(screen.messageFinders.last);
      final before = screen.app.http.requests.length;
      await screen.tap(find.text(tapped));

      expect(find.text('Copy message'), findsNothing);
      final RequestOptions request = screen.app.http.requests
          .skip(before)
          .single;
      expect({
        'request': {
          'method': request.method,
          'url': '${request.uri}'.split('?').first,
          'query': request.uri.queryParameters,
          'body': request.data,
        },
        'says': screen.notification,
      }, c.then);
    });
  });

  testWidgets('letting someone back in works once', (tester) async {
    await withChat(tester, moderator: true, moderates: ['2002'], (
      screen,
    ) async {
      screen.app.http.mock.onDelete(
        _bansUrl,
        (server) => server.reply(403, null),
      );
      await screen.receive([chatLine('Good morning'), _removed(600)]);

      await screen.longPress(screen.messageFinders.last);
      await screen.tap(find.text(_letBackIn));
      await screen.longPress(screen.messageFinders.last);
      expect(
        find.text(_letBackIn),
        findsOneWidget,
        reason: 'Twitch refused, so there is still something to remove',
      );

      screen.app.http.mock.onDelete(
        _bansUrl,
        (server) => server.reply(204, null),
      );
      await screen.tap(find.text(_letBackIn));
      await screen.longPress(screen.messageFinders.last);
      expect(find.text('Ban'), findsOneWidget);
      expect(find.text(_letBackIn), findsNothing);
    });
  });

  testWidgets('moderating from the sheet about a person', (tester) async {
    await withChat(tester, moderator: true, moderates: ['2002'], (
      screen,
    ) async {
      screen.app.http.mock.onPost(
        _bansUrl,
        data: Matchers.any,
        (server) => server.reply(
          200,
          reply([
            {'user_id': '1001'},
          ]),
        ),
      );
      await screen.receive([chatLine('Good morning')]);
      await screen.openPersonMenu('Rowan');
      await screen.tap(find.text('Ban'));
      expect(screen.app.http.requestsTo(_bansUrl).single.data, {
        'data': {'user_id': '1001'},
      });
      expect(screen.notification, 'Rowan banned');
      expect(find.text('Report Rowan'), findsNothing);
      expect(find.byTooltip('Reply'), findsOneWidget);
    });
  });

  testWidgets('asking for the moderator tools opens Twitch to allow them', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await screen.receive([userState(mod: true), chatLine('Good morning')]);
      await screen.longPress(screen.message('Good morning'));
      expect(find.text(_why), findsOneWidget);
      await screen.tap(find.text(_enable));
      expect(findWebView(), findsOneWidget);
      expect(find.text('Copy message'), findsNothing);
      final page = screen.app.phone.webViews.latest.loaded.last;
      expect(page.host, 'id.twitch.tv');
      expect(
        page.queryParameters['scope'],
        contains('moderator:manage:banned_users'),
      );
    });
  });
}

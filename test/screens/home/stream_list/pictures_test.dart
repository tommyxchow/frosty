import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/home/stream_list/stream_list_store.dart';
import 'package:frosty/screens/home/stream_list/streams_list.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/records.dart';
import '../../../support/test_app.dart';
import '../home_support.dart';

const _users = 'https://api.twitch.tv/helix/users';

void main() {
  for (final large in [false, true]) {
    // Pictures stay known, so each needs its own people.
    final who = large ? 'Large' : 'Small';
    testWidgets(
      'scrolling through 100 ${large ? 'large' : 'small'} cards looks '
      'their pictures up in 5 requests, one for each page',
      (tester) async {
        await withApp(tester, settings: {'largeStreamCard': large}, (
          app,
        ) async {
          app.twitchAnswers([
            for (var page = 0; page < 5; page++)
              {
                'asked': page == 0 ? '/streams' : '/streams?after=page-$page',
                'gives': {
                  'streams': [
                    for (var i = 0; i < 20; i++) '$who${100 + page * 20 + i}',
                  ],
                  if (page < 4) 'next': 'page-${page + 1}',
                },
              },
          ]);
          for (var page = 0; page < 5; page++) {
            final names = [
              for (var i = 0; i < 20; i++)
                '${who.toLowerCase()}${100 + page * 20 + i}',
            ];
            app.http.mock.onGet(
              _users,
              queryParameters: {'login': names},
              (server) => server.reply(
                200,
                reply([
                  for (final name in names) userJson(id: name, name: name),
                ]),
              ),
            );
          }
          final scroll = ScrollController();
          app.onClose(scroll.dispose);
          await app.show(
            Scaffold(
              body: StreamsList(
                listType: ListType.top,
                scrollController: scroll,
              ),
            ),
          );
          await tester.settle();
          await tester.scrollUntilVisible(
            find.text('${who}199'),
            300,
            maxScrolls: 200,
          );
          await tester.settle();

          final lookUps = [
            for (final request in app.http.requestsTo(_users))
              request.uri.queryParametersAll['login']!.length,
          ];
          expect(lookUps, [20, 20, 20, 20, 20]);
        });
      },
    );
  }
}

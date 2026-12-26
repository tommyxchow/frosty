import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/chat/widgets/add_chat_dialog.dart';
import 'package:frosty/widgets/skeleton_loader.dart';
import 'package:material_ui/material_ui.dart';

import '../chat_screen.dart';

const _searchUrl = 'https://api.twitch.tv/helix/search/channels';

final Finder _field = find.descendant(
  of: find.byType(AddChatSheet),
  matching: find.byType(TextField),
);
final Finder _loading = find.byType(ChannelSkeletonLoader);

Json _found(String id, String name, {String? login, bool live = false}) => {
  'id': id,
  'broadcaster_login': login ?? name.toLowerCase(),
  'display_name': name,
  'is_live': live,
  'started_at': live ? recordTime : '',
};

void _answer(
  ChatScreen screen,
  String query,
  List<Json> found, {
  int status = 200,
  Duration? delay,
}) => screen.app.http.mock.onGet(
  _searchUrl,
  queryParameters: {'first': '8', 'query': query},
  (server) => server.reply(status, reply(found), delay: delay),
);

Future<void> _openSearch(ChatScreen screen) async {
  await screen.tap(find.byTooltip('More'));
  await screen.tap(find.text('Add chat'));
}

/// Types [text] and waits [wait] for the search.
Future<void> _search(
  WidgetTester tester,
  String text, {
  Duration wait = const Duration(milliseconds: 300),
}) async {
  await tester.enterText(_field, text);
  await tester.pump();
  await tester.pump(wait);
  await tester.pump();
  await tester.pump();
}

List<String> _searched(ChatScreen screen) => [
  for (final request in screen.app.http.requestsTo(_searchUrl))
    request.uri.queryParameters['query']!,
];

void main() {
  testWidgets('it searches once typing stops', (tester) async {
    await withChat(tester, (screen) async {
      _answer(screen, 'fern', [
        _found('1002', 'Fern', live: true),
        _found('1003', 'フェルン', login: 'fern2'),
      ]);
      await _openSearch(screen);
      expect(find.text('Search for a channel to add'), findsOneWidget);

      const almost = Duration(milliseconds: 299);
      await _search(tester, 'fer', wait: almost);
      expect(_loading, findsWidgets);
      await _search(tester, 'fern', wait: almost);
      expect(_searched(screen), isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      expect(_searched(screen), ['fern']);

      await screen.settle();
      expect(_loading, findsNothing);
      expect(find.widgetWithText(ListTile, 'Fern'), findsOneWidget);
      expect(find.text('フェルン (fern2)'), findsOneWidget);
      // Only the live one says for how long.
      expect(
        [
          for (final tile in tester.widgetList<ListTile>(
            find.descendant(
              of: find.byType(AddChatSheet),
              matching: find.byType(ListTile),
            ),
          ))
            tile.subtitle != null,
        ],
        [true, false],
      );
    });
  });

  testWidgets('a channel named exactly like the search comes first', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      _answer(screen, 'fern', [
        _found('1003', 'Fernando', live: true),
        _found('1002', 'Fern'),
      ]);
      await _openSearch(screen);
      await _search(tester, 'fern');
      await screen.settle();
      double top(String name) =>
          tester.getTopLeft(find.widgetWithText(ListTile, name)).dy;
      expect(top('Fern'), lessThan(top('Fernando')));
    });
  });

  testWidgets('choosing a channel opens its chat', (tester) async {
    await withChat(tester, (screen) async {
      _answer(screen, 'fern', [_found('1002', 'Fern')]);
      await _openSearch(screen);
      await _search(tester, 'fern');
      await screen.tap(find.widgetWithText(ListTile, 'Fern'));
      expect(find.byType(AddChatSheet), findsNothing);
      await screen.joined('fern');
      expect(screen.tabs.activeTab.channelId, '1002');
    });
  });

  testWidgets('the last channel is clear of the navigation bar', (
    tester,
  ) async {
    tester.showNavigationBar();
    await withChat(tester, size: phoneLandscape, (screen) async {
      _answer(screen, 'fern', [
        for (var i = 1; i <= 8; i++) _found('100$i', 'Fern$i'),
      ]);
      await _openSearch(screen);
      await _search(tester, 'fern');
      await tester.expectLastClearOfNavigationBar(
        find.widgetWithText(ListTile, 'Fern8'),
        list: find.byType(ListView).last,
      );
    });
  });

  testWidgets('nobody is found', (tester) async {
    await withChat(tester, (screen) async {
      _answer(screen, 'nobody', []);
      await _openSearch(screen);
      await _search(tester, 'nobody');
      expect(find.text('No channels found'), findsOneWidget);
    });
  });

  testWidgets('a search that failed says so, and the next one can work', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      _answer(screen, 'fern', [], status: 500);
      _answer(screen, 'ferns', [_found('1002', 'Fern')]);
      await _openSearch(screen);
      await _search(tester, 'fern');
      expect(find.text("Couldn't search for channels"), findsOneWidget);
      await _search(tester, 'ferns');
      expect(find.text("Couldn't search for channels"), findsNothing);
      expect(find.widgetWithText(ListTile, 'Fern'), findsOneWidget);
    });
  });

  testWidgets('the search can be cleared, then left', (tester) async {
    await withChat(tester, (screen) async {
      _answer(screen, 'fern', [_found('1002', 'Fern')]);
      await _openSearch(screen);
      expect(find.byTooltip('Cancel'), findsNothing);
      await _search(tester, 'fern');
      expect(find.widgetWithText(ListTile, 'Fern'), findsOneWidget);

      await screen.tap(find.byTooltip('Clear'));
      expect(find.text('Search for a channel to add'), findsOneWidget);
      expect(tester.testTextInput.isVisible, isTrue);
      await screen.tap(find.byTooltip('Cancel'));
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.byTooltip('Cancel'), findsNothing);
    });
  });

  testWidgets('clearing before the search starts means no search', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await _openSearch(screen);
      await _search(tester, 'fern', wait: Duration.zero);
      await tester.tap(find.byTooltip('Clear'));
      await tester.pump(const Duration(seconds: 1));
      expect(_searched(screen), isEmpty);
      expect(_loading, findsNothing);
    });
  });

  testWidgets('a slow answer to an older search is left out', (tester) async {
    await withChat(tester, (screen) async {
      _answer(screen, 'fer', [
        _found('1004', 'Ferret'),
      ], delay: const Duration(seconds: 5));
      _answer(screen, 'fern', [_found('1002', 'Fern')]);
      await _openSearch(screen);
      await _search(tester, 'fer');
      await _search(tester, 'fern');
      expect(find.widgetWithText(ListTile, 'Fern'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await screen.settle();
      expect(find.widgetWithText(ListTile, 'Ferret'), findsNothing);
      expect(find.widgetWithText(ListTile, 'Fern'), findsOneWidget);
    });
  });

  testWidgets('an older search that fails late says nothing', (tester) async {
    await withChat(tester, (screen) async {
      _answer(
        screen,
        'fer',
        [],
        status: 500,
        delay: const Duration(seconds: 5),
      );
      _answer(screen, 'fern', [_found('1002', 'Fern')]);
      await _openSearch(screen);
      await _search(tester, 'fer');
      await _search(tester, 'fern');
      await tester.pump(const Duration(seconds: 5));
      await screen.settle();
      expect(find.widgetWithText(ListTile, 'Fern'), findsOneWidget);
      expect(find.text("Couldn't search for channels"), findsNothing);
    });
  });

  testWidgets('leaving before the search starts means no search', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await _openSearch(screen);
      await _search(tester, 'fern', wait: Duration.zero);
      // The sheet is gone before the 300 milliseconds without typing are over.
      Navigator.of(tester.element(_field)).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(find.byType(AddChatSheet), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(_searched(screen), isEmpty);
    });
  });
}

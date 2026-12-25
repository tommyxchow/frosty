import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/home/search/search.dart';
import 'package:frosty/widgets/skeleton_loader.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/cases.dart';
import '../../../support/records.dart';
import '../../../support/test_app.dart';
import '../home_support.dart';

const _hint = 'Search channels or categories';

void main() {
  runWidgetCases('home/search', (tester, c) async {
    await _play(tester, c, (app) async {
      expect({
        'shows': tester.shownText.where((words) => words != _hint).toList(),
        'loading': [
          if (tester.any(find.byType(ChannelSkeletonLoader))) 'channels',
          if (tester.any(find.byType(CategorySkeletonLoader))) 'categories',
        ],
        'asked': app.asked,
      }, c.then);
    });
  });

  runWidgetCases('home/search-history', (tester, c) async {
    await _play(tester, c, (app) async {
      expect(await _saved(), c.then['saved']);

      // What is saved is also what the next visit shows, up to eight.
      await tester.pumpWidget(const SizedBox());
      await _openSearch(tester, app);
      final saved = (c.then['saved'] as List).take(8);
      expect(
        tester.shownText.where((words) => words != _hint),
        saved.isEmpty ? ['No recent searches'] : ['HISTORY', 'Clear', ...saved],
      );
    });
  });

  runWidgetCases('home/search-channel-order', (tester, c) async {
    final found = c.given as List;
    await withApp(tester, (app) async {
      await _search(tester, app, 'tree', {'channels': found});
      final rows = tester.shownText;
      expect(
        rows.sublist(
          rows.indexOf('CHANNELS') + 1,
          rows.indexOf('Go to channel "tree"'),
        ),
        c.then,
      );
    });
  });

  runWidgetCases('home/search-category-order', (tester, c) async {
    await withApp(tester, (app) async {
      await _search(tester, app, c.given['typed'] as String, {
        'categories': c.given['found'],
      });
      final rows = tester.shownText;
      expect(
        rows.sublist(rows.indexOf('CATEGORIES') + 1, rows.indexOf(_hint)),
        c.then,
      );
    });
  });

  group('a channel that was found', () {
    final found = {
      'channels': [
        {'name': 'Rowan', 'live': true},
        'Rowdy',
        {'name': 'テスト', 'login': 'rowena'},
      ],
    };

    testWidgets('opens on a tap', (tester) async {
      await withApp(tester, (app) async {
        await _search(tester, app, 'row', found);
        await tester.tapAndWait(find.text('テスト (rowena)'));
        expect(tester.openChannel, (
          id: 'rowena',
          login: 'rowena',
          name: 'テスト',
        ));
      });
    });

    testWidgets('says how long it has been live, and only if it is', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        await _search(tester, app, 'row', found);
        expect(tester.liveFor, findsOneWidget);
        expect(
          find.descendant(
            of: find.widgetWithText(ListTile, 'Rowan'),
            matching: tester.liveFor,
          ),
          findsOneWidget,
        );
      });
    });

    testWidgets('can be reported but not blocked when signed out', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        await _search(tester, app, 'row', found);
        await tester.holdAndWait(find.text('Rowdy'));
        expect(find.text('Report Rowdy'), findsOneWidget);
        expect(find.text('Block Rowdy'), findsNothing);
        expect(find.text('Pin Rowdy'), findsNothing);
        expect(app.phone.system.haptics, contains('mediumImpact'));
      });
    });

    testWidgets('leaves the results once it is blocked', (tester) async {
      await withApp(tester, (app) async {
        await app.signIn();
        app.http.mock.onPut(
          'https://api.twitch.tv/helix/users/blocks',
          (server) => server.reply(204, null),
          queryParameters: {'target_user_id': 'rowdy'},
        );
        await _search(tester, app, 'row', found);
        await tester.holdAndWait(find.text('Rowdy'));
        await tester.tapAndWait(find.text('Block Rowdy'));
        await tester.tapAndWait(find.text('Block'));
        expect(find.text('Rowdy'), findsNothing);
        expect(find.text('Rowan'), findsOneWidget);
      });
    });
  });

  testWidgets('a category that was found opens its streams', (tester) async {
    await withApp(tester, (app) async {
      app.twitchAnswers([
        {
          'asked': '/games?id=gardening',
          'gives': {
            'categories': ['Gardening'],
          },
        },
        {
          'asked': '/streams?game_id=gardening',
          'gives': {
            'streams': ['Rowan'],
          },
        },
      ]);
      await _search(tester, app, 'gard', {
        'categories': ['Gardening'],
      });
      await tester.tapAndWait(find.text('Gardening'));
      expect(find.text('Rowan'), findsOneWidget);
      expect(find.byTooltip('Back'), findsOneWidget);
    });
  });

  group('opening what was found saves the words as they are', () {
    for (final opened in ['Rowan', 'Rowing', 'Go to channel "row"']) {
      testWidgets(opened, (tester) async {
        await withApp(tester, (app) async {
          app.twitchAnswers([
            {
              'asked': '/users?login=row',
              'gives': {'user': 'Row'},
            },
            {
              'asked': '/channels?broadcaster_id=row',
              'gives': {'channel': 'Row'},
            },
          ]);
          await _search(tester, app, 'rowa', {});
          await _type(tester, app, 'row', {
            'channels': ['Rowan'],
            'categories': ['Rowing'],
          });
          expect(await _saved(), ['rowa'], reason: 'they may type on');

          await tester.tapAndWait(find.text(opened));
          expect(await _saved(), ['row']);
        });
      });
    }

    testWidgets('and typing on keeps them', (tester) async {
      await withApp(tester, (app) async {
        await _search(tester, app, 'row', {
          'categories': ['Rowing'],
        });
        await tester.tapAndWait(find.text('Rowing'));
        await tester.tapAndWait(find.byTooltip('Back'));
        await _type(tester, app, 'row boat', {});
        expect(await _saved(), ['row boat', 'row']);
      });
    });
  });

  group('going straight to a channel that search misses', () {
    testWidgets('opens it by its exact name', (tester) async {
      await withApp(tester, (app) async {
        app.twitchAnswers([
          {
            'asked': '/users?login=hazel',
            'gives': {'user': 'Hazel'},
          },
          {
            'asked': '/channels?broadcaster_id=hazel',
            'gives': {'channel': 'Hazel'},
          },
        ]);
        await _search(tester, app, 'hazel', {});
        await tester.tapAndWait(find.text('Go to channel "hazel"'));
        expect(tester.openChannel, (
          id: 'hazel',
          login: 'hazel',
          name: 'Hazel',
        ));
      });
    });

    testWidgets('opens it once, however often it is tapped, and shows that it '
        'is on its way', (tester) async {
      await withApp(tester, (app) async {
        app.twitchAnswers([
          {
            'asked': '/users?login=hazel',
            'gives': {'user': 'Hazel'},
            'takes': 3,
          },
          {
            'asked': '/channels?broadcaster_id=hazel',
            'gives': {'channel': 'Hazel'},
          },
        ]);
        await _search(tester, app, 'hazel', {});
        final row = find.text('Go to channel "hazel"');
        final spinner = find.byType(CircularProgressIndicator);
        await tester.tap(row);
        await tester.after(1);
        expect(spinner, findsOneWidget);
        await tester.tap(row);
        await tester.after(1);
        expect(
          app.http.requestsTo('https://api.twitch.tv/helix/users'),
          hasLength(1),
        );
        await tester.after(1);
        await tester.slideIn();
        expect(tester.openChannel?.login, 'hazel');

        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.slideIn();
        await tester.slideIn();
        expect(row, findsOneWidget);
        expect(spinner, findsNothing);
      });
    });

    testWidgets('opens the last one that was tapped', (tester) async {
      await withApp(tester, (app) async {
        app.twitchAnswers([
          for (final (name, takes) in [('hazel', 3), ('birch', 1)]) ...[
            {
              'asked': '/users?login=$name',
              'gives': {'user': name},
              'takes': takes,
            },
            {
              'asked': '/channels?broadcaster_id=$name',
              'gives': {'channel': name},
            },
          ],
        ]);
        await _search(tester, app, 'hazel', {});
        await tester.tap(find.text('Go to channel "hazel"'));
        await tester.enterText(find.byType(TextField), 'birch');
        await tester.settle();
        await tester.tap(find.text('Go to channel "birch"'));
        await tester.after(1);
        await tester.slideIn();
        await tester.after(3);
        expect(tester.openChannel?.login, 'birch');
      });
    });

    Future<void> fails(
      WidgetTester tester, {
      required Json answer,
      required String says,
    }) async {
      await withApp(tester, (app) async {
        app.twitchAnswers([
          {'asked': '/users?login=hazel', ...answer},
        ]);
        await _search(tester, app, 'hazel', {});
        await tester.tapAndWait(find.text('Go to channel "hazel"'));
        expect(find.text(says), findsOneWidget);
        expect(tester.openChannel, isNull);
      });
    }

    testWidgets('says so when there is no such channel', (tester) async {
      await fails(
        tester,
        answer: {'gives': <String, Object>{}},
        says: 'There\'s no channel named "hazel"',
      );
    });

    for (final status in [400, 404]) {
      testWidgets('says there is no such channel when Twitch answers $status', (
        tester,
      ) async {
        await fails(
          tester,
          answer: {'status': status},
          says: 'There\'s no channel named "hazel"',
        );
      });
    }

    testWidgets('says so when Twitch is down', (tester) async {
      await fails(
        tester,
        answer: {'status': 500},
        says: 'Twitch has a problem right now. Try again later.',
      );
    });

    testWidgets('says so without a connection', (tester) async {
      await fails(
        tester,
        answer: {'offline': true},
        says: "Couldn't connect to Twitch. Check your internet connection.",
      );
    });

    testWidgets('says so when the answer makes no sense', (tester) async {
      await fails(
        tester,
        answer: {'gives': 'nonsense'},
        says: "Frosty couldn't read Twitch's answer. Try again later.",
      );
    });

    for (final answer in [
      {'status': 500},
      {'gives': 'nonsense'},
    ]) {
      testWidgets('says nothing about a late $answer to someone who already '
          'left', (tester) async {
        await withApp(tester, (app) async {
          app.twitchAnswers([
            {'asked': '/users?login=hazel', ...answer, 'takes': 3},
          ]);
          await _search(tester, app, 'hazel', {});
          await tester.tapAndWait(find.text('Go to channel "hazel"'));
          await tester.enterText(find.byType(TextField), '');
          await tester.settle();
          await tester.after(5);
          expect(find.byType(SnackBar), findsNothing);
        });
      });
    }

    testWidgets('does not pull a person back who already left', (tester) async {
      await withApp(tester, (app) async {
        app.twitchAnswers([
          {
            'asked': '/users?login=hazel',
            'gives': {'user': 'Hazel'},
            'takes': 3,
          },
          {
            'asked': '/channels?broadcaster_id=hazel',
            'gives': {'channel': 'Hazel'},
          },
        ]);
        await _search(tester, app, 'hazel', {});
        await tester.tapAndWait(find.text('Go to channel "hazel"'));
        await tester.enterText(find.byType(TextField), '');
        await tester.settle();
        await tester.after(5);
        expect(tester.openChannel, isNull);
      });
    });
  });

  group('the button in the search field', () {
    testWidgets('stops a search that was about to start', (tester) async {
      await withApp(tester, (app) async {
        await _openSearch(tester, app);
        await tester.enterText(find.byType(TextField), 'row');
        await tester.after(0.2);
        await tester.tap(find.byTooltip('Clear'));
        await tester.after(1);
        expect(app.asked, isEmpty);
        expect(await _saved(), isEmpty);
      });
    });

    testWidgets('is hidden until someone uses the field', (tester) async {
      await withApp(tester, (app) async {
        await _openSearch(tester, app);
        expect(find.byTooltip('Clear'), findsNothing);
        expect(find.byTooltip('Cancel'), findsNothing);

        await tester.enterText(find.byType(TextField), 'r');
        await tester.settle();
        expect(find.byTooltip('Clear'), findsOneWidget);
      });
    });

    testWidgets('clears the words first, then puts the keyboard away', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        await _openSearch(tester, app);
        await tester.enterText(find.byType(TextField), 'r');
        await tester.settle();

        await tester.tap(find.byTooltip('Clear'));
        await tester.settle();
        expect(find.text('r'), findsNothing);
        expect(tester.testTextInput.isVisible, isTrue);

        await tester.tap(find.byTooltip('Cancel'));
        await tester.settle();
        expect(tester.testTextInput.isVisible, isFalse);
      });
    });
  });
}

/// Opens search with what a case has saved, does each step, then [check]s.
Future<void> _play(
  WidgetTester tester,
  Case c,
  Future<void> Function(TestApp app) check,
) async {
  final given = c.given as Json;
  final saved = (given['saved'] as List? ?? []).cast<String>();
  await withApp(tester, preferences: {'search_history': saved}, (app) async {
    if (given['blocked'] case final List<dynamic> names) {
      await app.signIn(
        blocked: [for (final name in names) blockedJson(name as String)],
      );
    }
    app.twitchAnswers(given['server'] as List? ?? []);
    await _openSearch(tester, app);

    for (final step in c.when.cast<Json>()) {
      if (step['after'] case final num time) await tester.after(time);
      if (step['server'] case final List<dynamic> answers) {
        app.twitchAnswers(answers);
      }
      if (step['types'] case final String words) {
        await tester.enterText(find.byType(TextField), words);
      }
      if (step['presses'] == 'Enter') {
        await tester.testTextInput.receiveAction(TextInputAction.done);
      }
      if (step['taps'] case final String words) {
        await tester.tap(find.text(words));
      }
      await tester.settle();
    }
    await check(app);
  });
}

Future<void> _openSearch(WidgetTester tester, TestApp app) async {
  final scroll = ScrollController();
  app.onClose(scroll.dispose);
  await app.show(Scaffold(body: Search(scrollController: scroll)));
  await tester.settle();
}

/// Searches for [words], where Twitch finds [gives].
Future<void> _search(
  WidgetTester tester,
  TestApp app,
  String words,
  Json gives,
) async {
  await _openSearch(tester, app);
  await _type(tester, app, words, gives);
}

/// Types [words] in place of what is there, where Twitch finds [gives].
Future<void> _type(
  WidgetTester tester,
  TestApp app,
  String words,
  Json gives,
) async {
  app.twitchAnswers([
    {
      'asked': '/search/channels?first=8&query=$words',
      'gives': {'channels': gives['channels']},
    },
    {
      'asked': '/search/categories?first=8&query=$words',
      'gives': {'categories': gives['categories']},
    },
  ]);
  await tester.enterText(find.byType(TextField), words);
  await tester.after(0.3);
}

Future<List<String>?> _saved() async {
  final preferences = await SharedPreferences.getInstance();
  return preferences.getStringList('search_history');
}

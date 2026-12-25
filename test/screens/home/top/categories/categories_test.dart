import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/home/stream_list/streams_list.dart';
import 'package:frosty/screens/home/top/categories/categories.dart';
import 'package:frosty/screens/home/top/categories/category_streams.dart';
import 'package:frosty/widgets/skeleton_loader.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../support/test_app.dart';
import '../../home_support.dart';

void main() {
  group('the category list', () {
    testWidgets('has gray rows until the names arrive', (tester) async {
      await withApp(tester, (app) async {
        await _showList(tester, app, ['Gardening', 'Baking'], takes: 2);
        await tester.after(1);
        expect(tester.showsLoadingRows, isTrue);
        expect(tester.shownText, isEmpty);

        await tester.after(1);
        expect(tester.showsLoadingRows, isFalse);
        expect(tester.shownText, ['Gardening', 'Baking']);
      });
    });

    testWidgets('says so when there are none', (tester) async {
      await withApp(tester, (app) async {
        await _showList(tester, app, []);
        expect(tester.shownText, ['No top categories']);
      });
    });

    testWidgets('says what went wrong when it fails to load', (tester) async {
      await withApp(tester, (app) async {
        app.twitchAnswers([
          {'asked': '/games/top', 'offline': true},
        ]);
        await _openList(tester, app);
        expect(tester.shownText, [
          "Couldn't connect to Twitch. Check your internet connection.",
          'Try again',
        ]);

        _answerTop(app, ['Gardening']);
        await tester.tapAndWait(find.text('Try again'));
        expect(tester.shownText, ['Gardening']);
      });
    });

    testWidgets('reloads when pulled down, with a small vibration', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        await _showList(tester, app, ['Gardening']);
        _answerTop(app, ['Baking']);
        await tester.pullDown();
        expect(tester.shownText, ['Baking']);
        expect(app.phone.system.haptics, ['lightImpact']);
      });
    });

    testWidgets('loads when pulled down after a failure', (tester) async {
      await withApp(tester, (app) async {
        app.twitchAnswers([
          {'asked': '/games/top', 'offline': true},
        ]);
        await _openList(tester, app);
        _answerTop(app, ['Gardening'], takes: 10);
        await tester.pullDown();
        expect(tester.showsLoadingRows, isFalse, reason: 'the spinner is up');
        await tester.after(10);
        expect(tester.shownText, ['Gardening']);
      });
    });

    testWidgets('stays when a reload fails, which is said once', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        await _showList(tester, app, ['Gardening']);
        app.twitchAnswers([
          {'asked': '/games/top', 'status': 500},
        ]);
        await tester.pullDown();
        expect(tester.shownText, [
          'Gardening',
          'Twitch has a problem right now. Try again later.',
        ]);
        expect(find.byType(SnackBar), findsOneWidget);
      });
    });

    testWidgets('stays when the next page fails, and scrolling again tries '
        'again', (tester) async {
      await withApp(tester, (app) async {
        app.twitchAnswers([
          {'asked': '/games/top?after=page-2', 'status': 500},
        ]);
        await _showList(tester, app, ['Gardening'], next: 'page-2');
        await tester.after(60);
        expect(tester.shownText, [
          'Gardening',
          'Twitch has a problem right now. Try again later.',
          'Try again',
        ]);
        expect(app.asked, hasLength(2), reason: 'it waits for a scroll');

        app.twitchAnswers([
          {
            'asked': '/games/top?after=page-2',
            'gives': {
              'categories': ['Baking'],
            },
          },
        ]);
        await tester.drag(find.text('Gardening'), const Offset(0, -100));
        await tester.settle();
        expect(tester.shownText, ['Gardening', 'Baking']);
        await tester.slideIn();
      });
    });

    testWidgets('loads the next page once, well before the end', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        app.twitchAnswers([
          {
            'asked': '/games/top?after=page-2',
            'gives': {
              'categories': ['Last'],
            },
            'takes': 1,
          },
        ]);
        await _showList(tester, app, [
          for (var i = 1; i <= 30; i++) 'Category $i',
        ], next: 'page-2');
        // The ninth row from the end asks.
        await tester.scrollToward(
          'Category 22',
          () => expect(app.asked, ['/games/top']),
        );
        expect(app.asked, ['/games/top', '/games/top?after=page-2']);
        expect(find.text('Last'), findsNothing);

        await tester.after(1);
        await tester.scrollUntilVisible(find.text('Last'), 200);
        expect(app.asked, hasLength(2));
      });
    });

    testWidgets('fits a long name, and shows it without a picture', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        final name = 'Gardening and Everything Else ' * 5;
        await _showList(tester, app, [
          {'name': name, 'picture': ''},
        ]);
        expect(tester.shownText, [name]);
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('opens a category on a tap, and Back returns', (tester) async {
      await withApp(tester, (app) async {
        _answerCategory(app, streams: ['Rowan']);
        await _showList(tester, app, ['Gardening', 'Baking']);
        await tester.tapAndWait(find.text('Gardening'));
        expect(find.text('Rowan'), findsOneWidget);
        expect(find.text('Baking'), findsNothing);

        await tester.tapAndWait(find.byTooltip('Back'));
        expect(tester.shownText, ['Gardening', 'Baking']);
      });
    });
  });

  group("a category's page", () {
    testWidgets('has its name and its live streams', (tester) async {
      await withApp(tester, (app) async {
        _answerCategory(app, streams: ['Rowan', 'Maple']);
        await _openCategory(tester, app);
        expect(tester.shownText, [
          'Rowan',
          'Planting a tree',
          '1,234 viewers',
          'Maple',
          'Planting a tree',
          '1,234 viewers',
          'Gardening',
        ]);
      });
    });

    testWidgets('asks for everything once', (tester) async {
      await withApp(tester, (app) async {
        _answerCategory(app, streams: ['Rowan']);
        await _openCategory(tester, app);
        expect(app.asked..sort(), [
          '/games?id=gardening',
          '/streams?game_id=gardening',
        ]);
      });
    });

    testWidgets('shows its streams before its name has arrived', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        _answerCategory(app, streams: ['Rowan'], nameTakes: 2);
        await _openCategory(tester, app);
        await tester.after(1);
        expect(find.text('Rowan'), findsOneWidget);
        expect(find.text('Gardening'), findsNothing);

        await tester.after(1);
        expect(find.text('Gardening'), findsOneWidget);
      });
    });

    testWidgets('shows its streams alone when its name fails to load, and '
        'pulling down asks for the name again', (tester) async {
      await withApp(tester, (app) async {
        _answerCategory(app, streams: ['Rowan']);
        app.twitchAnswers([
          {'asked': '/games?id=gardening', 'status': 500},
        ]);
        await _openCategory(tester, app);
        await tester.after(60);
        expect(tester.shownText, ['Rowan', 'Planting a tree', '1,234 viewers']);
        // Only the pictures in the list are still gray.
        expect(
          find.byType(SkeletonLoader).evaluate(),
          find
              .descendant(
                of: find.byType(StreamsList),
                matching: find.byType(SkeletonLoader),
              )
              .evaluate(),
        );

        _answerCategory(app, streams: ['Rowan']);
        await tester.pullDown();
        expect(find.text('Gardening'), findsOneWidget);
      });
    });

    testWidgets('says that nobody is live when Twitch knows neither the '
        'category nor a stream in it', (tester) async {
      await withApp(tester, (app) async {
        app.twitchAnswers([
          {'asked': '/games?id=gardening', 'gives': <String, Object>{}},
          {'asked': '/streams?game_id=gardening', 'gives': <String, Object>{}},
        ]);
        await _openCategory(tester, app);
        expect(tester.showsLoadingRows, isFalse);
        expect(tester.shownText, ['No live streams']);
      });
    });

    testWidgets('fits a long name in large text', (tester) async {
      await withApp(tester, (app) async {
        final name = 'Gardening and Everything Else ' * 5;
        _answerCategory(app, name: name, streams: ['Rowan']);
        await _openCategory(tester, app, textScale: 1.5);
        expect(find.text(name), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('has a button to the top once someone has scrolled', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        _answerCategory(app, streams: [for (var i = 1; i <= 30; i++) 'Name$i']);
        await _openCategory(tester, app);
        final toTop = find.byTooltip('Scroll to top');
        expect(toTop, findsNothing);

        await tester.scrollUntilVisible(find.text('Name20'), 200);
        await tester.slideIn();
        expect(toTop, findsOneWidget);

        await tester.tapAndWait(toTop);
        await tester.slideIn();
        expect(find.text('Name1'), findsOneWidget);
        expect(toTop, findsNothing);

        await tester.scrollUntilVisible(find.text('Name30'), 200);
        await tester.fling(find.text('Name30'), const Offset(0, -2000), 5000);
        await tester.slideIn();
        await tester.slideIn();
        expect(toTop, findsNothing, reason: 'the end of the list hides it');
      });
    });
  });
}

void _answerTop(
  TestApp app,
  List<Object> names, {
  String? next,
  num takes = 0,
}) => app.twitchAnswers([
  {
    'asked': '/games/top',
    'gives': {'categories': names, 'next': next},
    'takes': takes,
  },
]);

Future<void> _showList(
  WidgetTester tester,
  TestApp app,
  List<Object> names, {
  String? next,
  num takes = 0,
}) async {
  _answerTop(app, names, next: next, takes: takes);
  await _openList(tester, app);
}

Future<void> _openList(WidgetTester tester, TestApp app) async {
  final scroll = ScrollController();
  app.onClose(scroll.dispose);
  await app.show(Scaffold(body: Categories(scrollController: scroll)));
  await tester.settle();
}

void _answerCategory(
  TestApp app, {
  required List<Object> streams,
  String name = 'Gardening',
  num nameTakes = 0,
}) => app.twitchAnswers([
  {
    'asked': '/games?id=gardening',
    'gives': {
      'categories': [name],
    },
    'takes': nameTakes,
  },
  {
    'asked': '/streams?game_id=gardening',
    'gives': {'streams': streams},
  },
]);

Future<void> _openCategory(
  WidgetTester tester,
  TestApp app, {
  double textScale = 1,
}) async {
  await app.show(
    const CategoryStreams(categoryId: 'gardening'),
    textScale: textScale,
  );
  await tester.settle();
}

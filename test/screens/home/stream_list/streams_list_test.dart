import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/home/stream_list/large_stream_card.dart';
import 'package:frosty/screens/home/stream_list/stream_card.dart';
import 'package:frosty/screens/home/stream_list/stream_list_store.dart';
import 'package:frosty/screens/home/stream_list/streams_list.dart';
import 'package:frosty/screens/home/top/categories/categories.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/cases.dart';
import '../../../support/records.dart';
import '../../../support/test_app.dart';
import '../home_support.dart';

const _followed = '/streams/followed?user_id=9001';
const _offline = '/channels/followed?user_id=9001&first=20';

void main() {
  runWidgetCases('home/stale-lists', (tester, c) async {
    final list = c.given['list'] as String;
    await withApp(tester, (app) async {
      if (list == 'followed') await app.signIn();
      _answerLists(app);

      var now = DateTime.parse(recordTime);
      final tab = ValueNotifier(0);
      app.onClose(tab.dispose);
      await _show(app, list, now: () => now, tab: tab);
      await tester.settle();

      for (final step in c.when.cast<Json>()) {
        if (step['server'] case final String server) {
          _answerLists(app, down: server == 'down');
        }
        final time = step['after'] as num;
        now = now.add(seconds(time));
        await tester.after(time);
        switch (step['do']) {
          case null:
            break;
          case 'leave the app':
            _setAppState(tester, AppLifecycleState.paused);
          case 'leave the app and come back':
            _leaveAndComeBack(tester);
          case 'open another tab and come back':
            tab.value = 1;
            await tester.settle();
            tab.value = 0;
          case 'pull down':
            await tester.pullDown();
          case 'turn the phone':
            tester.view.physicalSize = phoneLandscape;
          case final other:
            unknown(other);
        }
        await tester.settle();
      }

      final loads = app.asked.where((asked) => asked != '/games?id=gardening');
      expect({'loads': loads.length}, c.then);
      _setAppState(tester, AppLifecycleState.resumed);
    });
  });

  for (final list in ['top', 'categories']) {
    group('an old $list list', () {
      var now = DateTime.parse(recordTime);

      Future<void> open(WidgetTester tester, TestApp app) async {
        _answerLists(app, rows: 30);
        await _show(app, list, now: () => now);
        await tester.settle();
      }

      testWidgets('keeps its place when someone is far down, and reloads once '
          'they are back at the top', (tester) async {
        await withApp(tester, (app) async {
          await open(tester, app);
          await tester.scrollUntilVisible(find.text('Name20'), 200);
          now = now.add(const Duration(minutes: 5));
          tester.view.physicalSize = const Size(390, 700);
          await tester.settle();
          _leaveAndComeBack(tester);
          await tester.settle();
          expect(app.asked, hasLength(1));

          await tester.scrollUntilVisible(find.text('Name01'), -200);
          await tester.settle();
          expect(app.asked, hasLength(2));
        });
      });

      testWidgets('that never loaded loads at the next look', (tester) async {
        await withApp(tester, (app) async {
          _answerLists(app, down: true);
          await _show(app, list, now: () => now);
          await tester.settle();
          expect(tester.shownText, [_down, 'Try again']);

          _answerLists(app);
          _leaveAndComeBack(tester);
          await tester.settle();
          expect(find.text('Name01'), findsOneWidget);
          expect(app.asked, hasLength(2));
        });
      });

      testWidgets('says so once when it fails to reload', (tester) async {
        await withApp(tester, (app) async {
          await open(tester, app);

          Future<void> comeBack({
            required bool down,
            required bool says,
          }) async {
            _answerLists(app, rows: 30, down: down);
            _leaveAndComeBack(tester);
            await tester.settle();
            await tester.slideIn();
            expect(find.text(_down), says ? findsOneWidget : findsNothing);
            expect(find.text('Name01'), findsOneWidget);
            // The message goes away by itself.
            await tester.after(5);
            await tester.slideIn();
            expect(find.text(_down), findsNothing);
          }

          now = now.add(const Duration(minutes: 5));
          await comeBack(down: true, says: true);
          await comeBack(down: true, says: false);
          await comeBack(down: false, says: false);
          now = now.add(const Duration(minutes: 5));
          await comeBack(down: true, says: true);
          expect(app.asked, hasLength(5));
        });
      });

      testWidgets('says nothing over another page when it fails to reload', (
        tester,
      ) async {
        await withApp(tester, (app) async {
          await open(tester, app);
          now = now.add(const Duration(minutes: 5));
          _answerLists(app, down: true, takes: 10);
          _leaveAndComeBack(tester);
          await tester.settle();
          tester
              .state<NavigatorState>(find.byType(Navigator))
              .push(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(body: Text('a channel')),
                ),
              );
          await tester.slideIn();
          await tester.after(10);
          await tester.slideIn();
          expect(app.asked, hasLength(2));
          expect(find.text(_down), findsNothing);
        });
      });

      testWidgets('without rows says once that it failed to reload', (
        tester,
      ) async {
        await withApp(tester, (app) async {
          _answerLists(app, rows: 0);
          await _show(app, list, now: () => now);
          await tester.settle();
          now = now.add(const Duration(minutes: 5));
          _answerLists(app, down: true);
          _leaveAndComeBack(tester);
          await tester.settle();
          await tester.slideIn();
          expect(app.asked, hasLength(2));
          expect(find.text(_down), findsOneWidget);
          expect(find.byType(SnackBar), findsNothing);
        });
      });

      testWidgets('is still old after its next page loaded', (tester) async {
        await withApp(tester, (app) async {
          _answerLists(app, rows: 30, next: 'page-2');
          final path = list == 'top' ? '/streams' : '/games/top';
          app.twitchAnswers([
            {
              'asked': '$path?after=page-2',
              'gives': {
                list == 'top' ? 'streams' : 'categories': ['Last'],
              },
            },
          ]);
          await _show(app, list, now: () => now);
          await tester.settle();
          now = now.add(const Duration(minutes: 5));
          await tester.scrollUntilVisible(find.text('Last'), 200);
          expect(app.asked, [path, '$path?after=page-2']);

          await tester.scrollUntilVisible(find.text('Name01'), -200);
          _leaveAndComeBack(tester);
          await tester.settle();
          expect(app.asked, [path, '$path?after=page-2', path]);
        });
      });

      testWidgets('asks once when it failed and the screen changes size', (
        tester,
      ) async {
        await withApp(tester, (app) async {
          _answerLists(app, down: true);
          await _show(app, list, now: () => now);
          await tester.settle();
          for (final height in [800.0, 700.0, 600.0]) {
            // The keyboard does this while it slides.
            tester.view.physicalSize = Size(390, height);
            await tester.settle();
          }
          expect(app.asked, hasLength(1));
        });
      });

      testWidgets('is still old after two reloads at once failed', (
        tester,
      ) async {
        await withApp(tester, (app) async {
          await open(tester, app);
          now = now.add(const Duration(minutes: 5));
          _answerLists(app, down: true, takes: 10);
          _leaveAndComeBack(tester);
          await tester.settle();
          _leaveAndComeBack(tester);
          await tester.settle();
          expect(app.asked, hasLength(2), reason: 'it is reloading already');

          await tester.pullDown();
          await tester.after(10);
          await tester.slideIn();
          expect(app.asked, hasLength(3));

          _leaveAndComeBack(tester);
          await tester.settle();
          expect(app.asked, hasLength(4));
          await tester.after(10);
          await tester.slideIn();
        });
      });

      testWidgets('waits while another page is over it', (tester) async {
        await withApp(tester, (app) async {
          await open(tester, app);
          final navigator = tester.state<NavigatorState>(
            find.byType(Navigator),
          );
          navigator.push(
            MaterialPageRoute<void>(builder: (_) => const Text('a channel')),
          );
          await tester.slideIn();
          now = now.add(const Duration(minutes: 5));
          tester.view.physicalSize = phoneLandscape;
          await tester.settle();
          expect(app.asked, hasLength(1));

          navigator.pop();
          await tester.slideIn();
          expect(app.asked, hasLength(2));
        });
      });

      testWidgets('waits while another tab is open', (tester) async {
        await withApp(tester, (app) async {
          await open(tester, app);
          final tab = ValueNotifier(1);
          app.onClose(tab.dispose);
          await _show(app, list, now: () => now, tab: tab);
          await tester.settle();
          final before = app.asked.length;

          now = now.add(const Duration(minutes: 5));
          tester.view.physicalSize = phoneLandscape;
          await tester.settle();
          expect(app.asked, hasLength(before));

          tab.value = 0;
          await tester.settle();
          expect(app.asked, hasLength(before + 1));
        });
      });
    });
  }

  group('while the first page loads', () {
    testWidgets('gray rows stand in for the streams', (tester) async {
      await withApp(tester, (app) async {
        app.twitchAnswers([
          {
            'asked': '/streams',
            'gives': {
              'streams': ['Rowan'],
            },
            'takes': 2,
          },
        ]);
        await _show(app, 'top');
        await tester.after(1);
        expect(tester.showsLoadingRows, isTrue);
        expect(tester.shownText, isEmpty);

        await tester.after(1);
        expect(tester.showsLoadingRows, isFalse);
        expect(find.text('Rowan'), findsOneWidget);
      });
    });

    for (final (list, pins, large, shows) in [
      ('followed', ['maple'], false, ['PINNED', 'ALL']),
      ('followed', ['maple'], true, ['PINNED', 'ALL']),
      ('followed', <String>[], false, <String>[]),
      ('top', ['maple'], false, <String>[]),
    ]) {
      testWidgets('the pinned section ${shows.isEmpty ? 'is left out' : 'has '
                    'its place'} in the $list list with ${pins.length} pins, '
          '${large ? 'large' : 'small'} cards', (tester) async {
        await withApp(
          tester,
          settings: {'pinnedChannelIds': pins, 'largeStreamCard': large},
          (app) async {
            await app.signIn();
            app.twitchAnswers([
              for (final asked in [
                '/streams',
                _followed,
                '/streams?user_id=maple&first=100',
              ])
                {'asked': asked, 'gives': <String, Object>{}, 'takes': 2},
            ]);
            await _show(app, list);
            await tester.after(1);
            expect(tester.showsLoadingRows, isTrue);
            expect(tester.shownText, shows);
          },
        );
      });
    }
  });

  group('with nothing to show', () {
    Future<void> shows(
      WidgetTester tester,
      String list,
      Json answer,
      List<String> text,
    ) async {
      await withApp(tester, (app) async {
        if (list == 'followed') await app.signIn();
        app.twitchAnswers([
          for (final asked in [
            '/streams',
            _followed,
            '/streams?game_id=gardening',
          ])
            {'asked': asked, ...answer},
          {
            'asked': '/games?id=gardening',
            'gives': {
              'categories': ['Gardening'],
            },
          },
        ]);
        await _show(app, list);
        await tester.settle();
        expect(tester.shownText, text);
        expect(tester.showsLoadingRows, isFalse);
      });
    }

    const nobody = {'gives': <String, Object>{}};

    testWidgets('the top list says so', (tester) async {
      await shows(tester, 'top', nobody, ['No top streams']);
    });

    testWidgets('the followed list says so, above the offline section', (
      tester,
    ) async {
      await shows(tester, 'followed', nobody, [
        'No one you follow is live',
        'OFFLINE',
      ]);
    });

    testWidgets('offline channels can still be opened', (tester) async {
      await withApp(tester, (app) async {
        await app.signIn();
        app.twitchAnswers([
          {'asked': _followed, ...nobody},
          {
            'asked': _offline,
            'gives': {
              'followed': ['Hazel'],
            },
            'takes': 3,
          },
        ]);
        await _show(app, 'followed');
        await tester.settle();
        await tester.tapAndWait(find.text('OFFLINE'));
        expect(tester.shownText, ['No one you follow is live', 'OFFLINE']);
        await tester.after(2);
        expect(find.text('Hazel'), findsOneWidget);
      });
    });

    testWidgets('a category says so', (tester) async {
      await shows(tester, 'category', nobody, ['No live streams']);
    });

    testWidgets('a failure says what went wrong', (tester) async {
      await shows(
        tester,
        'top',
        {'offline': true},
        ["Couldn't connect to Twitch. Check your internet connection.", 'Try again'],
      );
      await shows(
        tester,
        'followed',
        {'status': 500},
        ['Twitch has a problem right now. Try again later.', 'Try again', 'OFFLINE'],
      );
    });

    testWidgets('Try again loads a list that failed', (tester) async {
      await withApp(tester, (app) async {
        app.twitchAnswers([
          {'asked': '/streams', 'offline': true},
        ]);
        await _show(app, 'top');
        await tester.settle();
        app.twitchAnswers([
          {
            'asked': '/streams',
            'gives': {
              'streams': ['Rowan'],
            },
          },
        ]);
        await tester.tapAndWait(find.text('Try again'));
        expect(find.text('Rowan'), findsOneWidget);
        expect(find.text('Try again'), findsNothing);
      });
    });

    // As after unfollowing a pinned channel.
    testWidgets('a pinned channel that is live is still shown', (tester) async {
      await withApp(
        tester,
        settings: {
          'pinnedChannelIds': ['maple'],
        },
        (app) async {
          await app.signIn();
          app.twitchAnswers([
            {'asked': _followed, ...nobody},
            {
              'asked': '/streams?user_id=maple&first=100',
              'gives': {
                'streams': ['Maple'],
              },
            },
          ]);
          await _show(app, 'followed');
          await tester.settle();
          expect(tester.shownText.where(_isNameOrHeader), [
            'PINNED',
            'Maple',
            'ALL',
            'OFFLINE',
          ]);
        },
      );
    });
  });

  group('pulling down', () {
    testWidgets('reloads the list with a small vibration', (tester) async {
      await withApp(tester, (app) async {
        await _showTop(tester, app, ['Rowan']);
        app.twitchAnswers([
          {
            'asked': '/streams',
            'gives': {
              'streams': ['Maple'],
            },
          },
        ]);
        await tester.pullDown();
        expect(find.text('Maple'), findsOneWidget);
        expect(find.text('Rowan'), findsNothing);
        expect(app.phone.system.haptics, ['lightImpact']);
        expect(find.byType(SnackBar), findsNothing);
      });
    });

    testWidgets('a failure keeps the streams and is said once', (tester) async {
      await withApp(tester, (app) async {
        await _showTop(tester, app, ['Rowan']);
        app.twitchAnswers([
          {'asked': '/streams', 'status': 500},
        ]);
        await tester.pullDown();
        expect(tester.shownText, [
          'Rowan',
          'Planting a tree',
          'Gardening',
          '1,234 viewers',
          'Twitch has a problem right now. Try again later.',
        ]);
        expect(find.byType(SnackBar), findsOneWidget);
      });
    });

    testWidgets('works again after a failure', (tester) async {
      await withApp(tester, (app) async {
        app.twitchAnswers([
          {'asked': '/streams', 'offline': true},
        ]);
        await _show(app, 'top');
        await tester.settle();
        app.twitchAnswers([
          {
            'asked': '/streams',
            'gives': {
              'streams': ['Rowan'],
            },
            'takes': 10,
          },
        ]);
        await tester.pullDown();
        expect(tester.showsLoadingRows, isFalse, reason: 'the spinner is up');
        await tester.after(10);
        expect(find.text('Rowan'), findsOneWidget);
      });
    });
  });

  group('scrolling down', () {
    testWidgets('loads the next page once, well before the end', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        app.twitchAnswers([
          {
            'asked': '/streams?after=page-2',
            'gives': {
              'streams': ['Last'],
            },
            'takes': 1,
          },
        ]);
        await _showTop(tester, app, _names(30), next: 'page-2');
        // The ninth row from the end asks.
        await tester.scrollToward(
          'Name22',
          () => expect(app.asked, ['/streams']),
        );
        expect(app.asked, ['/streams', '/streams?after=page-2']);
        expect(find.text('Last'), findsNothing);

        await tester.after(1);
        await tester.scrollUntilVisible(find.text('Last'), 200);
        expect(app.asked, hasLength(2));
      });
    });

    testWidgets('a next page that fails keeps the streams and says so below '
        'them, and scrolling again tries again', (tester) async {
      const message = "Couldn't connect to Twitch. Check your internet connection.";
      await withApp(tester, (app) async {
        app.twitchAnswers([
          {'asked': '/streams?after=page-2', 'offline': true},
        ]);
        await _showTop(tester, app, _names(5), next: 'page-2');
        expect(tester.shownText.where(_isNameOrHeader), _names(5));
        expect(tester.shownText.skip(tester.shownText.length - 2), [
          message,
          'Try again',
        ]);
        await tester.after(60);
        expect(app.asked, hasLength(2), reason: 'it waits for a scroll');

        app.twitchAnswers([
          {
            'asked': '/streams?after=page-2',
            'gives': {
              'streams': ['Last'],
            },
            'takes': 1,
          },
        ]);
        await tester.drag(find.text('Name05'), const Offset(0, -100));
        await tester.settle();
        expect(app.asked, hasLength(3));
        await tester.after(1);
        expect(find.text('Last'), findsOneWidget);
        expect(find.text(message), findsNothing);
        await tester.slideIn();
      });
    });

    testWidgets('Try again asks again for a next page that failed, once', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        app.twitchAnswers([
          {'asked': '/streams?after=page-2', 'status': 500},
        ]);
        await _showTop(tester, app, _names(5), next: 'page-2');
        app.twitchAnswers([
          {
            'asked': '/streams?after=page-2',
            'gives': {
              'streams': ['Last'],
            },
            'takes': 10,
          },
        ]);
        await tester.tapAndWait(find.text('Try again'));
        await tester.tapAndWait(find.text('Try again'));
        expect(app.asked, hasLength(3), reason: 'the second tap does nothing');
        await tester.after(10);
        expect(find.text('Last'), findsOneWidget);
        expect(find.text('Try again'), findsNothing);
      });
    });

    testWidgets('a first page of only blocked people keeps the gray rows until '
        'the next page is there', (tester) async {
      await withApp(tester, (app) async {
        await app.signIn(blocked: [blockedJson('Rowan')]);
        app.twitchAnswers([
          {
            'asked': '/streams?after=page-2',
            'gives': {
              'streams': ['Maple'],
            },
            'takes': 1,
          },
        ]);
        await _showTop(tester, app, ['Rowan'], next: 'page-2');
        expect(tester.showsLoadingRows, isTrue);
        await tester.after(1);
        expect(tester.shownText.where(_isNameOrHeader), ['Maple']);
      });
    });
  });

  group('the followed list', () {
    Future<void> show(
      WidgetTester tester,
      TestApp app, {
      required List<Object> live,
      List<Object> pinned = const [],
      List<Object> offline = const [],
      String? nextLive,
      String? nextOffline,
    }) async {
      await app.signIn();
      app.twitchAnswers([
        {
          'asked': _followed,
          'gives': {'streams': live, 'next': nextLive},
        },
        {
          'asked': '/streams?user_id=maple&first=100',
          'gives': {'streams': pinned},
        },
        {
          'asked': _offline,
          'gives': {'followed': offline, 'next': nextOffline},
        },
      ]);
      await _show(app, 'followed');
      await tester.settle();
    }

    testWidgets('has pinned channels on top, and only there', (tester) async {
      await withApp(
        tester,
        settings: {
          'pinnedChannelIds': ['maple'],
        },
        (app) async {
          await show(tester, app, live: ['Rowan', 'Maple'], pinned: ['Maple']);
          expect(tester.shownText.where(_isNameOrHeader), [
            'PINNED',
            'Maple',
            'ALL',
            'Rowan',
            'OFFLINE',
          ]);
        },
      );
    });

    testWidgets('has no pinned section while no pin is live', (tester) async {
      await withApp(
        tester,
        settings: {
          'pinnedChannelIds': ['maple'],
        },
        (app) async {
          await show(tester, app, live: ['Rowan']);
          expect(tester.shownText.where(_isNameOrHeader), ['Rowan', 'OFFLINE']);
        },
      );
    });

    for (final large in [false, true]) {
      testWidgets('a channel can be pinned and unpinned by holding it, '
          '${large ? 'large' : 'small'} cards', (tester) async {
        await withApp(tester, settings: {'largeStreamCard': large}, (
          app,
        ) async {
          await show(tester, app, live: ['Rowan', 'Maple'], pinned: ['Maple']);
          await tester.holdAndWait(_card('Maple'));
          await tester.tapAndWait(find.text('Pin Maple'));
          expect(app.settings.pinnedChannelIds, ['maple']);
          expect(tester.shownText.where(_isNameOrHeader), [
            'PINNED',
            'Maple',
            'ALL',
            'Rowan',
            'OFFLINE',
          ]);

          await tester.holdAndWait(_card('Maple'));
          await tester.tapAndWait(find.text('Unpin Maple'));
          expect(app.settings.pinnedChannelIds, isEmpty);
          expect(tester.shownText.where(_isNameOrHeader), [
            'Rowan',
            'Maple',
            'OFFLINE',
          ]);
        });
      });
    }

    testWidgets('a channel moves to the pinned ones without waiting for an '
        'answer', (tester) async {
      await withApp(tester, (app) async {
        await show(tester, app, live: ['Rowan', 'Maple']);
        app.twitchAnswers([
          {
            'asked': '/streams?user_id=maple&first=100',
            'gives': {
              'streams': ['Maple'],
            },
            'takes': 3,
          },
        ]);
        app.settings.pinnedChannelIds = ['maple'];
        for (final wait in [2, 1]) {
          await tester.after(wait);
          expect(tester.shownText.where(_isNameOrHeader), [
            'PINNED',
            'Maple',
            'ALL',
            'Rowan',
            'OFFLINE',
          ]);
        }
      });
    });

    testWidgets('offline channels open and close with a tap', (tester) async {
      await withApp(tester, (app) async {
        await show(tester, app, live: ['Rowan'], offline: ['Hazel']);
        expect(find.text('Hazel'), findsNothing);

        await tester.tapAndWait(find.text('OFFLINE'));
        expect(find.text('Hazel'), findsOneWidget);
        expect(app.phone.system.haptics, ['selectionClick']);

        // It can't be pinned while it is offline.
        await tester.holdAndWait(find.text('Hazel'));
        expect(find.text('Report Hazel'), findsOneWidget);
        expect(find.text('Pin Hazel'), findsNothing);
        await tester.tapAndWait(find.byType(ModalBarrier).last);

        await tester.tapAndWait(find.text('OFFLINE'));
        expect(find.text('Hazel'), findsNothing);
      });
    });

    testWidgets('a pinned channel can be unpinned while it is offline', (
      tester,
    ) async {
      await withApp(
        tester,
        settings: {
          'pinnedChannelIds': ['maple'],
        },
        (app) async {
          await show(tester, app, live: ['Rowan'], offline: ['Maple']);
          await tester.tapAndWait(find.text('OFFLINE'));
          await tester.holdAndWait(find.text('Maple'));
          await tester.tapAndWait(find.text('Unpin Maple'));
          expect(app.settings.pinnedChannelIds, isEmpty);
          expect(find.text('Maple'), findsOneWidget);
        },
      );
    });

    testWidgets("a pinned channel that isn't followed can be unpinned", (
      tester,
    ) async {
      await withApp(
        tester,
        settings: {
          'pinnedChannelIds': ['maple'],
        },
        (app) async {
          app.twitchAnswers([
            {
              'asked': '/users?id=maple',
              'gives': {'user': 'Maple'},
            },
          ]);
          await show(tester, app, live: [], offline: []);
          await tester.tapAndWait(find.text('OFFLINE'));
          expect(tester.shownText, [
            'No one you follow is live',
            'OFFLINE',
            'Maple',
            'Pinned',
          ]);

          await tester.holdAndWait(find.text('Maple'));
          await tester.tapAndWait(find.text('Unpin Maple'));
          expect(find.text('Maple'), findsNothing);
        },
      );
    });

    testWidgets('more offline channels load near the end of the section', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        await show(
          tester,
          app,
          live: ['Rowan'],
          offline: _names(30),
          nextOffline: 'page-2',
        );
        app.twitchAnswers([
          {
            'asked': '$_offline&after=page-2',
            'gives': {
              'followed': ['Last'],
            },
            'takes': 1,
          },
        ]);
        await tester.tapAndWait(find.text('OFFLINE'));
        // The fourth row from the end asks.
        await tester.scrollToward(
          'Name27',
          () => expect(app.asked.last, _offline),
        );
        expect(app.asked.last, '$_offline&after=page-2');
        await tester.scrollUntilVisible(find.text('Name28'), 100);
        await tester.after(1);
        await tester.scrollUntilVisible(find.text('Last'), 100);
        expect(app.asked.last, '$_offline&after=page-2');
        expect(app.asked.where((it) => it.startsWith(_offline)), hasLength(2));
      });
    });

    testWidgets('a first page of only pinned channels goes on to the next', (
      tester,
    ) async {
      await withApp(
        tester,
        settings: {
          'pinnedChannelIds': ['maple'],
        },
        (app) async {
          app.twitchAnswers([
            {
              'asked': '$_followed&after=page-2',
              'gives': {
                'streams': ['Rowan'],
              },
            },
          ]);
          await show(
            tester,
            app,
            live: ['Maple'],
            nextLive: 'page-2',
            pinned: ['Maple'],
          );
          expect(tester.shownText.where(_isNameOrHeader), [
            'PINNED',
            'Maple',
            'ALL',
            'Rowan',
            'OFFLINE',
          ]);
        },
      );
    });

    testWidgets('a first page of only live channels goes on to the next page '
        'of offline ones', (tester) async {
      await withApp(tester, (app) async {
        await show(
          tester,
          app,
          live: ['Rowan'],
          offline: ['Rowan'],
          nextOffline: 'page-2',
        );
        app.twitchAnswers([
          {
            'asked': '$_offline&after=page-2',
            'gives': {
              'followed': ['Hazel'],
            },
          },
        ]);
        await tester.tapAndWait(find.text('OFFLINE'));
        expect(app.asked.last, '$_offline&after=page-2');
        expect(find.text('Hazel'), findsOneWidget);
      });
    });

    testWidgets('offline channels that fail to load say so in their section', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        await show(tester, app, live: ['Rowan']);
        app.twitchAnswers([
          {'asked': _offline, 'status': 500},
        ]);
        await tester.tapAndWait(find.text('OFFLINE'));
        expect(tester.shownText, [
          'Rowan',
          'Planting a tree',
          'Gardening',
          '1,234 viewers',
          'OFFLINE',
          'Twitch has a problem right now. Try again later.',
          'Try again',
        ]);

        // Scrolling on an empty section asks once more, not for good.
        await tester.after(60);
        expect(app.asked.where((it) => it.startsWith(_offline)), hasLength(1));
        app.twitchAnswers([
          {
            'asked': _offline,
            'gives': {
              'followed': ['Hazel'],
            },
          },
        ]);
        await tester.drag(find.text('OFFLINE'), const Offset(0, -100));
        await tester.settle();
        expect(find.text('Hazel'), findsOneWidget);
      });
    });

    testWidgets('pinned channels that fail to load say so in their section', (
      tester,
    ) async {
      await withApp(
        tester,
        settings: {
          'pinnedChannelIds': ['maple'],
        },
        (app) async {
          await app.signIn();
          app.twitchAnswers([
            {
              'asked': _followed,
              'gives': {
                'streams': ['Rowan'],
              },
            },
            {'asked': '/streams?user_id=maple&first=100', 'status': 500},
          ]);
          await _show(app, 'followed');
          await tester.settle();
          expect(tester.shownText, [
            'PINNED',
            'Twitch has a problem right now. Try again later.',
            'Try again',
            'ALL',
            'Rowan',
            'Planting a tree',
            'Gardening',
            '1,234 viewers',
            'OFFLINE',
          ]);

          app.twitchAnswers([
            {
              'asked': '/streams?user_id=maple&first=100',
              'gives': {
                'streams': ['Maple'],
              },
            },
          ]);
          await tester.tapAndWait(find.text('Try again'));
          expect(find.text('Maple'), findsOneWidget);
        },
      );
    });

    testWidgets('pinning asks once, however many lists were closed before', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        await show(tester, app, live: ['Maple'], pinned: ['Maple']);
        await tester.pumpWidget(const SizedBox());
        await _show(app, 'followed');
        await tester.settle();

        await tester.holdAndWait(_card('Maple'));
        await tester.tapAndWait(find.text('Pin Maple'));
        expect(
          app.asked.where((it) => it.startsWith('/streams?user_id=')),
          hasLength(1),
        );
      });
    });
  });

  testWidgets('a new card size shows at once, without asking again', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await _showTop(tester, app, ['Rowan']);
      expect(find.text('1,234 viewers'), findsOneWidget);
      app.settings.largeStreamCard = true;
      await tester.settle();
      expect(find.text('1,234 viewers'), findsNothing);
      expect(find.text('1,234'), findsOneWidget);
      expect(app.asked, ['/streams']);
    });
  });

  testWidgets('someone who gets blocked leaves the list', (tester) async {
    await withApp(tester, (app) async {
      await app.signIn();
      app.http.mock.onPut(
        'https://api.twitch.tv/helix/users/blocks',
        (server) => server.reply(204, null),
        queryParameters: {'target_user_id': 'rowan'},
      );
      await _showTop(tester, app, ['Rowan', 'Maple']);
      await tester.holdAndWait(_card('Rowan'));
      expect(find.text('Pin Rowan'), findsNothing);
      await tester.tapAndWait(find.text('Block Rowan'));
      await tester.tapAndWait(find.text('Block'));
      expect(tester.shownText.where(_isNameOrHeader), ['Maple']);
    });
  });
}

/// A name in these tests is one word, and so is a header.
bool _isNameOrHeader(String words) =>
    !words.contains(' ') &&
    !['Gardening', '1,234', 'Try again'].contains(words);

List<String> _names(int count) => [
  for (var i = 1; i <= count; i++) 'Name${'$i'.padLeft(2, '0')}',
];

/// Where to hold a card for its menu. Holding the words shows them in full.
Finder _card(String name) => find.descendant(
  of: find.ancestor(
    of: find.text(name),
    matching: find.byWidgetPredicate(
      (it) => it is StreamCard || it is LargeStreamCard,
    ),
  ),
  matching: find.textContaining('1,234'),
);

void _setAppState(WidgetTester tester, AppLifecycleState state) =>
    tester.binding.handleAppLifecycleStateChanged(state);

void _leaveAndComeBack(WidgetTester tester) {
  _setAppState(tester, AppLifecycleState.paused);
  _setAppState(tester, AppLifecycleState.resumed);
}

Future<void> _show(
  TestApp app,
  String list, {
  DateTime Function() now = DateTime.now,
  ValueNotifier<int>? tab,
}) async {
  final scroll = ScrollController();
  app.onClose(scroll.dispose);
  final screen = list == 'categories'
      ? Categories(scrollController: scroll, now: now)
      : StreamsList(
          listType: ListType.values.byName(list),
          categoryId: list == 'category' ? 'gardening' : null,
          scrollController: scroll,
          now: now,
        );
  await app.show(
    Scaffold(
      body: tab == null
          ? screen
          : ValueListenableBuilder(
              valueListenable: tab,
              builder: (_, index, _) => IndexedStack(
                index: index,
                children: [screen, const Text('another tab')],
              ),
            ),
    ),
  );
}

const _down = 'Twitch has a problem right now. Try again later.';

/// Answers every list with [rows] rows, or fails when Twitch is [down].
void _answerLists(
  TestApp app, {
  int rows = 1,
  bool down = false,
  num takes = 0,
  String? next,
}) => app.twitchAnswers([
  for (final asked in ['/streams', _followed, '/streams?game_id=gardening'])
    {
      'asked': asked,
      'takes': takes,
      if (down)
        'status': 500
      else
        'gives': {'streams': _names(rows), 'next': next},
    },
  for (final asked in ['/games/top', '/games?id=gardening'])
    {
      'asked': asked,
      'takes': takes,
      if (down)
        'status': 500
      else
        'gives': {'categories': _names(rows), 'next': next},
    },
]);

Future<void> _showTop(
  WidgetTester tester,
  TestApp app,
  List<Object> streams, {
  String? next,
}) async {
  app.twitchAnswers([
    {
      'asked': '/streams',
      'gives': {'streams': streams, 'next': next},
    },
  ]);
  await _show(app, 'top');
  await tester.settle();
}

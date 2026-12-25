import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/home/home.dart';
import 'package:frosty/screens/home/home_store.dart';
import 'package:frosty/screens/home/top/top.dart';
import 'package:frosty/widgets/frosty_cached_network_image.dart';
import 'package:frosty/widgets/live_indicator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/cases.dart';
import '../../support/fake_phone.dart';
import '../../support/records.dart';
import '../../support/status_bar.dart';
import '../../support/test_app.dart';
import 'home_support.dart';

void main() {
  runWidgetCases('home/tabs', (tester, c) async {
    await _withHome(tester, signedIn: c.given['signedIn'] as bool, (app) async {
      for (final step in c.when.cast<Json>()) {
        if (step['taps'] case final String tab) {
          await tester.tapAndWait(_tab(tab));
        }
        switch (step['signs']) {
          case 'in':
            await app.signIn();
          case 'out':
            await _signOut(tester, app);
        }
        await tester.settle();
      }
      expect({
        'title': tester
            .widget<Text>(
              find.descendant(
                of: find.byType(AppBar),
                matching: find.byType(Text),
              ),
            )
            .data,
        'tabs': [
          for (final name in ['Following', 'Top', 'Search'])
            if (tester.any(_tab(name))) name,
        ],
        'vibrations': app.phone.system.haptics
            .where((it) => it == 'selectionClick')
            .length,
      }, c.then);
    });
  });

  runWidgetCases('home/release-notes', (tester, c) async {
    final lastSeen = c.given['lastSeen'] as String?;
    final version = c.given['version'] as String;
    await withApp(tester, preferences: {'last_shown_version': ?lastSeen}, (
      app,
    ) async {
      fakePackageInfo(version: version);
      await app.show(const Home());
      await tester.settle();
      await tester.slideIn();
      final opens = tester.any(find.text('Release notes'));
      expect(opens, c.then['opensByItself']);
      expect(await _lastSeen(), lastSeen);

      if (opens) {
        await tester.tapAndWait(find.byTooltip('Back'));
        expect(await _lastSeen(), version, reason: 'closing them counts');
      }
    });
  });

  testWidgets('the clock and battery stay readable when the phone turns dark', (
    tester,
  ) async {
    await _withHome(tester, (_) => expectReadableStatusBar(tester));
  });

  group('signing in and out', () {
    testWidgets('shows the lists of whoever is signed in', (tester) async {
      await _withHome(tester, (app) async {
        expect(find.text('Top01'), findsOneWidget);
        await app.signIn();
        await tester.settle();
        expect(find.text('Top01'), findsOneWidget);
        await tester.tapAndWait(_tab('Following'));
        expect(find.text('Followed01'), findsOneWidget);
        expect(find.text('Top01'), findsNothing);

        await _signOut(tester, app);
        await tester.settle();
        expect(find.text('Top01'), findsOneWidget);
        expect(find.text('Followed01'), findsNothing);
      });
    });

    testWidgets('keeps the words in the search field and the Top list', (
      tester,
    ) async {
      await _withHome(tester, (app) async {
        await tester.tapAndWait(_tab('Search'));
        await tester.enterText(find.byType(TextField), 'row');
        await tester.settle();
        await app.signIn();
        await tester.settle();
        expect(find.text('row'), findsOneWidget);

        await _signOut(tester, app);
        await tester.settle();
        await tester.tapAndWait(_tab('Search'));
        expect(find.text('row'), findsOneWidget);
        expect(app.asked.where((asked) => asked == '/streams'), hasLength(1));
      });
    });

    testWidgets('as someone else shows the channels that person follows', (
      tester,
    ) async {
      await _withHome(tester, signedIn: true, (app) async {
        app.twitchAnswers([
          {
            'asked': '/streams/followed?user_id=9002',
            'gives': {
              'streams': ['Hazel'],
            },
          },
        ]);
        await app.signIn(
          user: userJson(id: '9002', name: 'Birch'),
        );
        await tester.settle();
        expect(find.text('Hazel'), findsOneWidget);
        expect(find.text('Followed01'), findsNothing);
      });
    });

    testWidgets("puts the person's own picture on the settings button", (
      tester,
    ) async {
      await _withHome(tester, (app) async {
        final picture = find.descendant(
          of: find.byTooltip('Settings'),
          matching: find.byType(FrostyCachedNetworkImage),
        );
        expect(picture, findsNothing);
        await app.signIn();
        await tester.settle();
        expect(
          tester.widget<FrostyCachedNetworkImage>(picture).imageUrl,
          'https://example.com/9001.png',
        );
      });
    });
  });

  group('the top page', () {
    testWidgets('has streams first, and categories next to them', (
      tester,
    ) async {
      await _withHome(tester, (app) async {
        expect(app.asked, ['/streams'], reason: 'categories can wait');
        await tester.tapAndWait(find.text('Categories'));
        expect(find.text('Category01'), findsOneWidget);
        expect(find.text('Top01'), findsNothing);
      });
    });

    testWidgets('keeps both lists when swiping between them', (tester) async {
      await _withHome(tester, (app) async {
        for (final left in [true, false, true]) {
          await tester.fling(
            find.byType(TabBarView),
            Offset(left ? -300 : 300, 0),
            1000,
          );
          await tester.slideIn();
        }
        expect(find.text('Category01'), findsOneWidget);
        expect(app.asked, ['/streams', '/games/top']);
      });
    });
  });

  testWidgets('the list next to the open one in Top reloads once it is open', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      app.twitchAnswers([
        {
          'asked': '/streams',
          'gives': {
            'streams': ['Rowan'],
          },
        },
        {
          'asked': '/games/top',
          'gives': {
            'categories': ['Gardening'],
          },
        },
      ]);
      var now = DateTime.parse(recordTime);
      await _showTopSection(tester, app, now: () => now);
      await tester.tapAndWait(find.text('Categories'));
      expect(app.asked, ['/streams', '/games/top']);

      now = now.add(const Duration(minutes: 5));
      _leaveAndComeBack(tester);
      await tester.settle();
      expect(app.asked, ['/streams', '/games/top', '/games/top']);

      await tester.tapAndWait(find.text('Streams'));
      expect(app.asked, ['/streams', '/games/top', '/games/top', '/streams']);
    });
  });

  testWidgets('lists that all fail to reload show one message at a time', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      List<Json> answers({required bool down}) => [
        for (final (asked, kind, name) in [
          ('/streams', 'streams', 'Rowan'),
          ('/games/top', 'categories', 'Gardening'),
        ])
          {
            'asked': asked,
            if (down)
              'status': 500
            else
              'gives': {
                kind: [name],
              },
          },
      ];
      app.twitchAnswers(answers(down: false));
      var now = DateTime.parse(recordTime);
      await _showTopSection(tester, app, now: () => now);
      await tester.tapAndWait(find.text('Categories'));
      await tester.tapAndWait(find.text('Streams'));

      now = now.add(const Duration(minutes: 5));
      app.twitchAnswers(answers(down: true));
      _leaveAndComeBack(tester);
      await tester.settle();
      await tester.tapAndWait(find.text('Categories'));
      expect(app.asked, hasLength(4), reason: 'both failed');
      expect(find.byType(SnackBar), findsOneWidget);

      // One stays for four seconds, and none is waiting behind it.
      for (var i = 0; i < 30; i++) {
        await tester.after(0.2);
      }
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('tapping the open tab scrolls to the top', () {
    Future<void> scrollsUp(
      WidgetTester tester, {
      required String tab,
      required String first,
      required String last,
    }) async {
      await tester.scrollUntilVisible(
        find.text(last).hitTestable(),
        200,
        scrollable: _openList,
      );
      expect(find.text(first).hitTestable(), findsNothing);
      await tester.tapAndWait(_tab(tab));
      expect(find.text(first).hitTestable(), findsOneWidget);
    }

    for (final signedIn in [false, true]) {
      final who = signedIn ? 'signed in' : 'signed out';

      testWidgets('in the top streams, $who', (tester) async {
        await _withHome(tester, signedIn: signedIn, (app) async {
          if (signedIn) await tester.tapAndWait(_tab('Top'));
          await scrollsUp(tester, tab: 'Top', first: 'Top01', last: 'Top20');
        });
      });

      testWidgets('in the categories, $who, leaving the streams alone', (
        tester,
      ) async {
        await _withHome(tester, signedIn: signedIn, (app) async {
          if (signedIn) await tester.tapAndWait(_tab('Top'));
          // This leaves the row under the bar at the top, with others below.
          await tester.scrollUntilVisible(
            find.text('Top20').hitTestable(),
            200,
            scrollable: _openList,
          );
          await tester.tapAndWait(find.text('Categories'));
          await scrollsUp(
            tester,
            tab: 'Top',
            first: 'Category01',
            last: 'Category20',
          );
          await tester.tapAndWait(find.text('Streams'));
          expect(find.text('Top23').hitTestable(), findsOneWidget);
        });
      });

      testWidgets('in the search history, $who', (tester) async {
        await _withHome(tester, signedIn: signedIn, size: phoneLandscape, (
          app,
        ) async {
          await tester.tapAndWait(_tab('Search'));
          await scrollsUp(
            tester,
            tab: 'Search',
            first: 'search 1',
            last: 'search 8',
          );
        });
      });
    }

    testWidgets('in the followed streams', (tester) async {
      await _withHome(tester, signedIn: true, (app) async {
        await scrollsUp(
          tester,
          tab: 'Following',
          first: 'Followed01',
          last: 'Followed20',
        );
      });
    });

    testWidgets('but coming back to a tab leaves it where it was', (
      tester,
    ) async {
      await _withHome(tester, (app) async {
        await tester.scrollUntilVisible(
          find.text('Top20').hitTestable(),
          200,
          scrollable: _openList,
        );
        await tester.tapAndWait(_tab('Search'));
        await tester.tapAndWait(_tab('Top'));
        expect(find.text('Top23').hitTestable(), findsOneWidget);
      });
    });

    for (final (tab, signedIn) in [
      ('Top', false),
      ('Top', true),
      ('Following', true),
    ]) {
      testWidgets('and leaves the hidden search page alone when $tab is empty, '
          '${signedIn ? 'signed in' : 'signed out'}', (tester) async {
        await _withHome(
          tester,
          signedIn: signedIn,
          nobodyLive: true,
          size: phoneLandscape,
          (app) async {
            await tester.tapAndWait(_tab('Search'));
            await tester.scrollUntilVisible(
              find.text('search 8').hitTestable(),
              200,
              scrollable: _openList,
            );
            await tester.tapAndWait(_tab(tab));
            await tester.tapAndWait(_tab(tab));
            await tester.tapAndWait(_tab('Search'));
            expect(find.text('search 8').hitTestable(), findsOneWidget);
          },
        );
      });
    }
  });

  testWidgets('words typed in search are still there after a look at Top', (
    tester,
  ) async {
    await _withHome(tester, (app) async {
      await tester.tapAndWait(_tab('Search'));
      await tester.enterText(find.byType(TextField), 'row');
      await tester.after(1);
      await tester.tapAndWait(_tab('Top'));
      await tester.tapAndWait(_tab('Search'));
      expect(find.text('row'), findsOneWidget);
      expect(find.text('Go to channel "row"'), findsNothing);
      expect(find.text('Unable to load channels'), findsOneWidget);
    });
  });

  testWidgets('a live dot in search stands still while another tab is open', (
    tester,
  ) async {
    await _withHome(tester, (app) async {
      app.twitchAnswers([
        {
          'asked': '/search/channels?first=8&query=row',
          'gives': {
            'channels': [
              {'name': 'Rowan', 'live': true},
            ],
          },
        },
        {
          'asked': '/search/categories?first=8&query=row',
          'gives': <String, Object>{},
        },
      ]);
      await tester.tapAndWait(_tab('Search'));
      await tester.enterText(find.byType(TextField), 'row');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.settle();
      expect(find.byType(LiveIndicator), findsOneWidget);
      bool moves() => TickerMode.valuesOf(
        tester.element(find.byType(LiveIndicator, skipOffstage: false)),
      ).enabled;
      expect(moves(), isTrue);

      await tester.tapAndWait(_tab('Top'));
      expect(moves(), isFalse);
      await tester.tapAndWait(_tab('Search'));
      expect(moves(), isTrue);
    });
  });

  testWidgets('a tap next to the search field puts the keyboard away', (
    tester,
  ) async {
    await _withHome(tester, (app) async {
      await tester.tapAndWait(_tab('Search'));
      await tester.showKeyboard(find.byType(TextField));
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(find.text('HISTORY'));
      await tester.settle();
      expect(tester.testTextInput.isVisible, isFalse);
    });
  });

  testWidgets('tapping the empty search field offers to cancel', (
    tester,
  ) async {
    await _withHome(tester, (app) async {
      await tester.tapAndWait(_tab('Search'));
      expect(find.byTooltip('Cancel'), findsNothing);
      await tester.tapAndWait(find.byType(TextField));
      await tester.tapAndWait(find.byTooltip('Cancel'));
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.byTooltip('Cancel'), findsNothing);
    });
  });

  testWidgets('settings open from any tab', (tester) async {
    await _withHome(tester, signedIn: true, (app) async {
      for (final tab in ['Following', 'Top', 'Search']) {
        await tester.tapAndWait(_tab(tab));
        await tester.tapAndWait(find.byTooltip('Settings'));
        expect(_tab(tab), findsNothing);
        expect(find.text('Settings'), findsOneWidget);
        await tester.tapAndWait(find.byTooltip('Back'));
        expect(_tab(tab), findsOneWidget);
      }
    });
  });

  testWidgets('the screen may turn any way', (tester) async {
    await _withHome(tester, (app) async {
      expect(app.phone.system.allowedOrientations, isEmpty);
    });
  });
}

/// A tab at the bottom.
Finder _tab(String name) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(name));

/// The list on the screen, not one behind another tab.
final _openList = find
    .byWidgetPredicate(
      (it) => it is Scrollable && it.axisDirection == AxisDirection.down,
    )
    .hitTestable();

/// Opens the app's first screen with 30 rows in every list.
Future<void> _withHome(
  WidgetTester tester,
  Future<void> Function(TestApp app) body, {
  bool signedIn = false,
  bool nobodyLive = false,
  Size size = phonePortrait,
}) async {
  List<String> thirty(String name) => [
    for (var i = 1; i <= 30; i++) '$name${'$i'.padLeft(2, '0')}',
  ];
  await withApp(
    tester,
    preferences: {
      'last_shown_version': '5.2.0',
      'search_history': [for (var i = 1; i <= 8; i++) 'search $i'],
    },
    (app) async {
      app.twitchAnswers([
        {
          'asked': '/streams',
          'gives': {'streams': nobodyLive ? <String>[] : thirty('Top')},
        },
        {
          'asked': '/streams/followed?user_id=9001',
          'gives': {'streams': nobodyLive ? <String>[] : thirty('Followed')},
        },
        {
          'asked': '/games/top',
          'gives': {'categories': thirty('Category')},
        },
      ]);
      if (signedIn) await app.signIn();
      await app.show(const Home(), size: size);
      await tester.settle();
      await body(app);
    },
  );
}

Future<void> _showTopSection(
  WidgetTester tester,
  TestApp app, {
  required DateTime Function() now,
}) async {
  final store = HomeStore(authStore: app.auth);
  app.onClose(store.dispose);
  await app.show(
    Scaffold(
      body: TopSection(homeStore: store, now: now),
    ),
  );
  await tester.settle();
}

void _leaveAndComeBack(WidgetTester tester) {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
}

/// Signs out through the app, which then needs a token of its own.
Future<void> _signOut(WidgetTester tester, TestApp app) async {
  app.http.mock.onPost(
    'https://id.twitch.tv/oauth2/token',
    (server) => server.reply(200, {'access_token': 'FAKE-DEFAULT-TOKEN'}),
  );
  await tester.pumpThrough(app.auth.logout());
}

Future<String?> _lastSeen() async {
  final preferences = await SharedPreferences.getInstance();
  return preferences.getString('last_shown_version');
}

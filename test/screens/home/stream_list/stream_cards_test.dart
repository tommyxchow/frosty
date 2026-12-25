import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/followed_channel.dart';
import 'package:frosty/screens/home/stream_list/offline_channel_card.dart';
import 'package:frosty/screens/home/stream_list/stream_list_store.dart';
import 'package:frosty/screens/home/stream_list/streams_list.dart';
import 'package:frosty/screens/home/top/categories/categories.dart';
import 'package:frosty/screens/home/top/categories/category_streams.dart';
import 'package:frosty/widgets/frosty_cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/cases.dart';
import '../../../support/records.dart';
import '../../../support/test_app.dart';
import '../home_support.dart';

/// As long as a name on Twitch gets, in the widest letter.
const _longName = 'WWWWWWWWWWWWWWWWWWWWWWWWW';

void main() {
  runWidgetCases('home/stream-cards', (tester, c) async {
    final settings = {
      'largeStreamCard': c.given['largeCards'],
      'showThumbnails': c.given['pictures'],
    };
    await withApp(tester, settings: settings, (app) async {
      await _showStream(
        tester,
        app,
        c.given['stream'] as Json,
        inCategory: c.given['list'] == 'category',
      );
      expect({
        'picture': tester.any(find.byType(FrostyCachedNetworkImage)),
        'shows': tester.shownText,
        'liveFor': tester.any(tester.liveFor),
      }, c.then);
    });
  });

  runWidgetCases('home/following-for', (tester, c) async {
    await withApp(tester, (app) async {
      final {'days': int days, 'hours': int hours, 'minutes': int minutes} =
          c.given as Json;
      await _showOffline(app, {
        'name': 'Hazel',
        'followedAt': DateTime.now()
            .subtract(Duration(days: days, hours: hours, minutes: minutes))
            .toUtc()
            .toIso8601String(),
      });
      expect(tester.shownText, ['Hazel', c.then['shows']]);
    });
  });

  runWidgetCases('home/pictures', (tester, c) async {
    final {
      'on': String on,
      'screenWidth': int screenWidth,
      'pixelRatio': int pixelRatio,
      'address': String address,
    } = c.given as Json;
    final settings = {'largeStreamCard': on == 'large card'};
    await withApp(tester, settings: settings, (app) async {
      final category = {
        'gives': {
          'categories': [
            {'name': 'Gardening', 'picture': address},
          ],
        },
      };
      app.twitchAnswers([
        {
          'asked': '/streams',
          'gives': {
            'streams': [
              {'name': 'Rowan', 'picture': address},
            ],
          },
        },
        {'asked': '/games/top', ...category},
        {'asked': '/games?id=gardening', ...category},
        {'asked': '/streams?game_id=gardening', 'gives': <String, Object>{}},
      ]);
      final scroll = ScrollController();
      app.onClose(scroll.dispose);
      await app.show(switch (on) {
        'small card' || 'large card' => const Scaffold(
          body: StreamsList(listType: ListType.top),
        ),
        'category' => Scaffold(body: Categories(scrollController: scroll)),
        'category page' => const CategoryStreams(categoryId: 'gardening'),
        _ => unknown(on),
      }, size: Size(screenWidth.toDouble(), 900));
      tester.view
        ..devicePixelRatio = pixelRatio.toDouble()
        ..physicalSize =
            Size(screenWidth.toDouble(), 900) * pixelRatio.toDouble();
      await tester.settle();

      final pictures = tester.widgetList<FrostyCachedNetworkImage>(
        find.byType(FrostyCachedNetworkImage),
      );
      expect(pictures.single.imageUrl, c.then);
    });
  });

  for (final large in [false, true]) {
    group(large ? 'a large card' : 'a small card', () {
      final settings = {'largeStreamCard': large};

      testWidgets('opens the channel on a tap', (tester) async {
        await withApp(tester, settings: settings, (app) async {
          await _showStream(tester, app, {'name': 'テスト', 'login': 'rowan'});
          await tester.tapAndWait(find.textContaining('1,234'));
          expect(tester.openChannel, (
            id: 'rowan',
            login: 'rowan',
            name: 'テスト',
          ));
        });
      });

      testWidgets('has a menu when held, with a small vibration', (
        tester,
      ) async {
        await withApp(tester, settings: settings, (app) async {
          await _showStream(tester, app, {'name': 'テスト', 'login': 'rowan'});
          await tester.holdAndWait(find.textContaining('1,234'));
          expect(find.text('Report テスト (rowan)'), findsOneWidget);
          expect(find.textContaining('Block'), findsNothing);
          expect(find.textContaining('Pin'), findsNothing);
          expect(app.phone.system.haptics, contains('mediumImpact'));
        });
      });

      // The address of a stream's picture never changes, so only the name it is
      // kept under makes the app load a newer one.
      testWidgets('keeps its picture for five minutes of the clock', (
        tester,
      ) async {
        await withApp(tester, settings: settings, (app) async {
          const address = 'https://example.com/rowan-{width}x{height}.jpg';
          String keptAs(DateTime time) =>
              '$address-${time.day}-${time.hour}-${time.minute ~/ 5}';
          final before = DateTime.now();
          await _showStream(tester, app, {'name': 'Rowan', 'picture': address});
          final after = DateTime.now();
          expect(
            tester
                .widget<FrostyCachedNetworkImage>(
                  find.byType(FrostyCachedNetworkImage),
                )
                .cacheKey,
            // The five minutes may end while the card is drawn.
            anyOf(keptAs(before), keptAs(after)),
          );
        });
      });

      testWidgets('shows its words in full when they are held', (tester) async {
        await withApp(tester, settings: settings, (app) async {
          final title = 'Planting a tree ' * 9;
          await _showStream(tester, app, {'name': 'Rowan', 'title': title});
          expect(find.text(title.trim()), findsOneWidget);
          await tester.holdAndWait(find.text(title.trim()));
          expect(find.text(title.trim()), findsNWidgets(2));
          expect(find.text('Report Rowan'), findsNothing);
        });
      });

      testWidgets('shows its words when the stream has no picture', (
        tester,
      ) async {
        await withApp(tester, settings: settings, (app) async {
          await _showStream(tester, app, {'name': 'Rowan', 'picture': ''});
          expect(find.text('Rowan'), findsOneWidget);
          expect(find.text('Planting a tree'), findsOneWidget);
        });
      });

      testWidgets('fits a long title and category in large text', (
        tester,
      ) async {
        await withApp(tester, settings: settings, (app) async {
          await _showStream(tester, app, {
            'name': 'Rowan',
            'title': 'Planting a tree ' * 9,
            'category': 'Gardening and Everything Else ' * 3,
          }, textScale: 1.5);
          expect(tester.takeException(), isNull);
        });
      });
    });
  }

  testWidgets('a small card fits a long name', (tester) async {
    await withApp(tester, (app) async {
      await _showStream(tester, app, {'name': _longName});
      expect(tester.takeException(), isNull);
    });
  });

  // Bug: the name runs off the screen and pushes the title out. It should be
  // cut off with dots, as on a small card.
  testWidgets('a large card does not fit a long name', (tester) async {
    await withApp(tester, settings: {'largeStreamCard': true}, (app) async {
      await _showStream(tester, app, {'name': _longName});
      expect('${tester.takeException()}', contains('overflowed'));
    });
  });

  group("a card's category", () {
    void answerCategory(TestApp app) => app.twitchAnswers([
      {
        'asked': '/games?id=501',
        'gives': {
          'categories': ['Gardening'],
        },
      },
      {
        'asked': '/streams?game_id=501',
        'gives': {
          'streams': ['Maple'],
        },
      },
    ]);

    testWidgets('opens on a tap on a small card', (tester) async {
      await withApp(tester, (app) async {
        answerCategory(app);
        await _showStream(tester, app, {'name': 'Rowan'});
        await tester.tapAndWait(find.text('Gardening'));
        expect(find.text('Maple'), findsOneWidget);
        expect(tester.openChannel, isNull);
      });
    });

    testWidgets('opens on a double tap on a large card', (tester) async {
      await withApp(tester, settings: {'largeStreamCard': true}, (app) async {
        answerCategory(app);
        await _showStream(tester, app, {'name': 'Rowan'});
        await tester.tap(find.text('Gardening'));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tapAndWait(find.text('Gardening'));
        expect(find.text('Maple'), findsOneWidget);
        expect(tester.openChannel, isNull);
      });
    });

    testWidgets('that is missing opens the channel instead', (tester) async {
      await withApp(tester, (app) async {
        await _showStream(tester, app, {'name': 'Rowan', 'category': ''});
        await tester.tapAndWait(find.text('No Category'));
        expect(tester.openChannel?.login, 'rowan');
      });
    });
  });

  testWidgets('holding the picture of a small card shows it large', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await _showStream(tester, app, {'name': 'Rowan'});
      await tester.longPress(find.byType(FrostyCachedNetworkImage));
      // The picture keeps a spinner turning, so this can't wait for it.
      await tester.slideIn();
      expect(find.text('View original'), findsOneWidget);
      expect(find.text('Report Rowan'), findsNothing);
      expect(app.phone.system.haptics, contains('lightImpact'));
    });
  });

  group('an offline channel', () {
    testWidgets('opens on a tap', (tester) async {
      await withApp(tester, (app) async {
        await _showOffline(app, {'name': 'テスト', 'login': 'hazel'});
        await tester.tapAndWait(find.text('テスト (hazel)'));
        expect(tester.openChannel, (id: 'hazel', login: 'hazel', name: 'テスト'));
      });
    });

    testWidgets('has a menu when held', (tester) async {
      await withApp(tester, (app) async {
        await app.signIn();
        await _showOffline(app, {'name': 'Hazel'});
        await tester.holdAndWait(find.text('Hazel'));
        expect(find.text('Block Hazel'), findsOneWidget);
        expect(find.text('Report Hazel'), findsOneWidget);
        expect(app.phone.system.haptics, contains('mediumImpact'));
      });
    });

    testWidgets('fits a long name in large text', (tester) async {
      await withApp(tester, (app) async {
        await _showOffline(app, {'name': _longName}, textScale: 1.5);
        expect(tester.takeException(), isNull);
      });
    });
  });
}

/// Shows [it] as the only stream of a list.
Future<void> _showStream(
  WidgetTester tester,
  TestApp app,
  Json it, {
  bool inCategory = false,
  double textScale = 1,
}) async {
  app.twitchAnswers([
    for (final asked in ['/streams', '/streams?game_id=gardening'])
      {
        'asked': asked,
        'gives': {
          'streams': [it],
        },
      },
    {
      'asked': '/games?id=gardening',
      'gives': {
        'categories': ['Gardening'],
      },
    },
  ]);
  await app.show(
    Scaffold(
      body: StreamsList(
        listType: inCategory ? ListType.category : ListType.top,
        categoryId: inCategory ? 'gardening' : null,
      ),
    ),
    textScale: textScale,
  );
  await tester.settle();
}

Future<void> _showOffline(TestApp app, Json it, {double textScale = 1}) =>
    app.show(
      Scaffold(
        body: OfflineChannelCard(
          channelInfo: FollowedChannel.fromJson(followedChannel(it)),
          showPinOption: false,
        ),
      ),
      textScale: textScale,
    );

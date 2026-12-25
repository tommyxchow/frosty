import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/channel.dart';
import 'package:frosty/models/stream.dart';
import 'package:frosty/screens/channel/video/stream_info_bar.dart';
import 'package:frosty/screens/home/top/categories/category_streams.dart';
import 'package:frosty/services/shared_timer_service.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/cases.dart';
import '../../../support/records.dart';
import '../../../support/test_app.dart';

final _live = StreamTwitch.fromJson(streamJson());
final _offline = Channel.fromJson(channelJson());

void main() {
  runWidgetCases('channel/stream_info', (tester, c) async {
    final live = c.given['live'];
    final offline = c.given['offline'];
    final leaveOut = c.given['leaveOut'] ?? const [];

    await withApp(tester, (app) async {
      // The first one to listen sets the clock. That has to be before the start
      // times below are worked out, since a slow first frame takes a while.
      final clock = SharedTimerService.instance;
      void listen() {}
      clock.addListener(listen);
      addTearDown(() => clock.removeListener(listen));
      await app.show(
        Scaffold(
          body: StreamInfoBar(
            isOffline: offline != null,
            displayName: c.given['openedAs'],
            userLogin: c.given['login'],
            showUptime: !leaveOut.contains('time'),
            showViewerCount: !leaveOut.contains('viewers'),
            showCategory: !leaveOut.contains('game'),
            streamInfo: live == null
                ? null
                : StreamTwitch.fromJson(
                    streamJson(
                      name: live['name'],
                      login: live['login'],
                      title: live['title'],
                      game: live['game'],
                      viewers: live['viewers'],
                      startedAt: clock.currentTime
                          .subtract(Duration(seconds: live['liveFor']))
                          .toUtc()
                          .toIso8601String(),
                    ),
                  ),
            offlineChannelInfo: offline == null
                ? null
                : Channel.fromJson(
                    channelJson(
                      name: offline['name'],
                      login: offline['login'],
                      title: offline['title'],
                      game: offline['game'],
                    ),
                  ),
          ),
        ),
      );

      expect([
        for (final text in tester.widgetList<Text>(find.byType(Text)))
          text.data,
      ], c.then['shows']);
      List<String?> pictures() => _asked(app, 'users', 'login');
      await tester.pumpUntil(
        () => pictures().isNotEmpty,
        waitingFor: 'the app to ask for a picture',
      );
      expect(pictures(), [c.then['pictureOf']]);
    });
  });

  testWidgets('tapping the name, title or game shows all of it', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await app.show(Scaffold(body: StreamInfoBar(streamInfo: _live)));
      for (final text in ['Rowan', 'Planting a tree', 'Gardening']) {
        expect(find.text(text), findsOneWidget);
        await tester.tap(find.text(text));
        // The game waits to see if a second tap follows.
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text(text), findsNWidgets(2));
        await tester.pump(const Duration(seconds: 3));
        await tester.pump(const Duration(seconds: 1));
      }
    });
  });

  testWidgets(
    'on a stream card only holding shows all of it, so a tap can open '
    'the stream',
    (tester) async {
      await withApp(tester, (app) async {
        await app.show(
          Scaffold(
            body: StreamInfoBar(
              streamInfo: _live,
              tooltipTriggerMode: TooltipTriggerMode.longPress,
            ),
          ),
        );
        await tester.tap(find.text('Planting a tree'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Planting a tree'), findsOneWidget);

        await tester.longPress(find.text('Planting a tree'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Planting a tree'), findsNWidgets(2));
      });
    },
  );

  for (final (state, bar) in [
    ('live', StreamInfoBar(streamInfo: _live)),
    ('offline', StreamInfoBar(offlineChannelInfo: _offline, isOffline: true)),
  ]) {
    testWidgets('tapping the game of a channel that is $state twice opens its '
        'streams', (tester) async {
      await withApp(tester, (app) async {
        app.http.mock
          ..onGet(
            'https://api.twitch.tv/helix/streams',
            (server) => server.reply(200, reply([])),
            queryParameters: {'game_id': '501'},
          )
          ..onGet(
            'https://api.twitch.tv/helix/games',
            (server) => server.reply(200, reply([categoryJson()])),
            queryParameters: {'id': '501'},
          );
        await app.show(Scaffold(body: bar));
        await _doubleTap(tester, find.text('Gardening'));

        expect(find.byType(CategoryStreams), findsOneWidget);
        await tester.pumpUntil(
          () => _asked(app, 'streams', 'game_id').contains('501'),
          waitingFor: 'the app to ask for the streams of the game',
        );
      });
    });
  }

  testWidgets('a game Twitch gives no id for opens nothing', (tester) async {
    await withApp(tester, (app) async {
      await app.show(
        Scaffold(
          body: StreamInfoBar(
            offlineChannelInfo: Channel.fromJson(channelJson(gameId: '')),
            isOffline: true,
          ),
        ),
      );
      await _doubleTap(tester, find.text('Gardening'));
      expect(find.byType(CategoryStreams), findsNothing);
    });
  });

  testWidgets('a game that can not be tapped still shows', (tester) async {
    await withApp(tester, (app) async {
      for (final bar in [
        StreamInfoBar(streamInfo: _live, tappableCategory: false),
        StreamInfoBar(
          offlineChannelInfo: _offline,
          isOffline: true,
          tappableCategory: false,
        ),
      ]) {
        await app.show(Scaffold(body: bar));
        await _doubleTap(tester, find.text('Gardening').first);
        expect(find.byType(CategoryStreams), findsNothing);
      }
    });
  });

  testWidgets('a channel in a shared chat has a ring around its picture', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final ring = paints..circle(style: PaintingStyle.stroke);
      const quiet = StreamInfoBar(isOffline: true, displayName: 'Rowan');
      await app.show(const Scaffold(body: quiet));
      expect(find.byType(StreamInfoBar), isNot(ring));

      const shared = StreamInfoBar(
        isOffline: true,
        displayName: 'Rowan',
        isInSharedChatMode: true,
      );
      await app.show(const Scaffold(body: shared));
      expect(find.byType(StreamInfoBar), ring);
    });
  });

  testWidgets('a long title fits a narrow screen with large text', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await app.show(
        Scaffold(
          body: StreamInfoBar(
            streamInfo: StreamTwitch.fromJson(
              streamJson(
                title: 'Planting a tree, then another tree ' * 5,
                game: 'Gardening for people with very long afternoons',
              ),
            ),
          ),
        ),
        size: const Size(320, 640),
        textScale: 1.5,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Rowan'), findsOneWidget);
    });
  });

  // Twitch allows 25 letters.
  testWidgets('with larger text, a name as long as Twitch allows is cut short '
      'beside the video buttons', (tester) async {
    await withApp(tester, (app) async {
      await app.show(
        Scaffold(
          body: SizedBox(
            // An upright phone, less the back and settings buttons.
            width: phonePortrait.width - 2 * kMinInteractiveDimension,
            child: StreamInfoBar(
              streamInfo: StreamTwitch.fromJson(
                streamJson(name: 'MapleTreeGardenWatcher_42'),
              ),
              showUptime: false,
              showViewerCount: false,
            ),
          ),
        ),
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull);
      final name = find.text('MapleTreeGardenWatcher_42');
      expect(tester.getSize(name).width, greaterThan(200));
      expect(
        tester.getRect(name).right,
        lessThanOrEqualTo(tester.getRect(find.byType(StreamInfoBar)).right),
      );
    });
  });
}

/// What the app put in [parameter] each time it asked Twitch for [what].
List<String?> _asked(TestApp app, String what, String parameter) => [
  for (final request in app.http.requestsTo(
    'https://api.twitch.tv/helix/$what',
  ))
    request.uri.queryParameters[parameter],
];

Future<void> _doubleTap(WidgetTester tester, Finder what) async {
  await tester.tap(what);
  await tester.pump(const Duration(milliseconds: 80));
  await tester.tap(what);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

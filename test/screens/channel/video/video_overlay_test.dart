import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/video/video_overlay.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/cases.dart';
import '../../../support/records.dart';
import '../../../support/test_app.dart';
import '../channel_screen.dart';

const _sizes = {
  'upright': phonePortrait,
  'sideways': phoneLandscape,
  'tablet sideways': tabletLandscape,
};

void main() {
  runWidgetCases('channel/video_controls', (tester, c) async {
    final settings = {
      ...?c.given['settings'] as Map<String, dynamic>?,
      if (c.given['player'] == 'web') ...webPlayer,
    };
    await withApp(tester, settings: settings, (app) async {
      final screen = ChannelScreen(tester, app);
      app.phone.player.answers['getLatencyToLive'] = c.given['secondsBehind'];
      switch (c.given['channel']) {
        case 'live':
          answerChannelInfo(app, stream: streamJson());
        case 'offline':
          answerChannelInfo(app, channel: channelJson());
        case 'no answer':
          answerChannelInfo(app);
      }
      await screen.open(size: _sizes[c.given['phone']]!);

      switch (c.given['video']) {
        case 'playing':
          await screen.play();
        case 'paused':
          await screen.play();
          app.phone.player.report('pause');
        case 'loading':
          await tester.pumpUntil(
            () => screen.seesText('Planting a tree'),
            waitingFor: 'Twitch to say who is live',
          );
        case null:
          await screen.waitUntilOffline();
      }
      await tester.pump();

      expect(screen.hasControls, isTrue);
      expect(_buttons(tester, screen), c.then['buttons']);
      expect(_texts(tester, screen), c.then['shows']);
    });
  });

  runWidgetCases('channel/quality_choices', (tester, c) async {
    final web = c.given['player'] == 'web';
    final offered = [...c.given['offered'] as List].cast<String>();

    await withApp(tester, settings: web ? webPlayer : const {}, (app) async {
      final screen = ChannelScreen(tester, app);
      answerChannelInfo(app, stream: streamJson());
      await screen.open(
        forSubscribers: [...?c.given['forSubscribers'] as List?],
      );
      await screen.play(qualities: offered);

      Future<void> openSheet() async {
        await tester.tap(find.byIcon(Icons.settings));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('QUALITY'), findsOneWidget);
      }

      await openSheet();
      for (final step in c.when) {
        await tester.tap(find.widgetWithText(ListTile, step['pick']));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        if (c.then['subscribersOnly'].contains(step['pick'])) continue;
        expect(find.text('QUALITY'), findsNothing);
        await openSheet();
      }

      final rows = tester.widgetList<ListTile>(find.byType(ListTile));
      String label(ListTile row) => (row.title! as Text).data!;
      expect([
        for (final row in rows)
          if (row.enabled) label(row),
      ], c.then['choices']);
      expect(
        [
          for (final row in rows)
            if (row.trailing != null) label(row),
        ],
        [?c.then['chosen']],
      );
      expect([
        for (final row in rows)
          if (!row.enabled) label(row),
      ], c.then['subscribersOnly']);
      expect(
        find.text('Subscribers only'),
        findsNWidgets(c.then['subscribersOnly'].length),
      );

      if (c.when.isEmpty) return;
      expect(_qualityAskedOf(app, web: web), c.then['asked']);
      final preferences = await SharedPreferences.getInstance();
      expect(
        preferences.getString('last_stream_quality_rowan'),
        c.then['remembered'],
      );
    });
  });

  runWidgetCases('channel/rotate_button', (tester, c) async {
    await withApp(tester, (app) async {
      final screen = ChannelScreen(tester, app);
      app.phone.system.heldAs = c.given['heldAs'];
      answerChannelInfo(app, stream: streamJson());
      await screen.open(size: _sizes[c.given['screen']]!);
      await screen.play();

      await screen.tapButton(
        c.given['screen'] == 'upright'
            ? 'Enter landscape mode'
            : 'Exit landscape mode',
      );
      expect(screen.system.rotations, c.then['allows']);
      if (c.given['screen'] == 'upright') {
        expect(screen.system.asksHowItIsHeld, isTrue);
      }
    });
  });

  testWidgets('a screen reader can say what each button on the video does', (
    tester,
  ) async {
    await _watching(tester, (app, screen) async {
      final buttons = find.descendant(
        of: find.byType(VideoOverlay),
        matching: find.byType(IconButton),
      );
      expect([
        for (final button in tester.elementList(buttons))
          tester
              .getSemantics(find.byElementPredicate((it) => it == button))
              .tooltip,
      ], [
        'Back',
        'Video settings',
        'Pause',
        'Enter picture-in-picture',
        'Refresh',
        'Enter landscape mode',
      ]);
    });
  });

  for (final web in [false, true]) {
    final player = web ? 'the web player' : 'the native player';

    testWidgets('pause and play reach $player, and the button follows what it '
        'does', (tester) async {
      await _watching(tester, web: web, (app, screen) async {
        app.phone.player.calls.clear();
        await screen.tapButton('Pause');
        expect(_toldTo(app, 'pause', web: web), isTrue);
        expect(find.byTooltip('Pause'), findsOneWidget);
        screen.report(playing: false);
        await tester.pump();

        app.phone.player.calls.clear();
        await screen.tapButton('Play');
        expect(_toldTo(app, 'play', web: web), isTrue);
        screen.report(playing: true);
        await tester.pump();
        expect(find.byTooltip('Pause'), findsOneWidget);
      });
    });

    testWidgets('refresh loads the stream again in $player', (tester) async {
      await _watching(tester, web: web, (app, screen) async {
        int loads() => web
            ? app.phone.webViews.latest.loaded.length
            : app.phone.player.callsTo('load').length;
        expect(loads(), 1);

        await tester.tap(find.byTooltip('Refresh'));
        await tester.pumpUntil(
          () => loads() == 2,
          waitingFor: 'the stream to load again',
        );
        await tester.pump();
        expect(app.phone.system.haptics, ['lightImpact']);
        expect(screen.isSeen(screen.spinner), isTrue);
        expect(find.byTooltip('Pause'), findsNothing);

        screen.report(playing: true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(screen.isSeen(screen.spinner), isFalse);
      });
    });
  }

  for (final web in [false, true]) {
    final player = web ? 'the web player' : 'the native player';

    testWidgets('$player starts with the quality picked on the last visit', (
      tester,
    ) async {
      const offered = ['Auto', '480p30', '720p60'];
      Future<void> openSheet() async {
        await tester.tap(find.byIcon(Icons.settings));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      }

      await _watching(tester, web: web, qualities: offered, (
        app,
        screen,
      ) async {
        await openSheet();
        await tester.tap(find.widgetWithText(ListTile, '480p30'));
        await screen.wait(const Duration(milliseconds: 500));
        await screen.goBack();
        app.phone.player.calls.clear();

        await screen.openAnother(id: '1001', name: 'Rowan');
        await screen.play(qualities: offered);
        await tester.pumpUntil(
          () => _qualityAskedOf(app, web: web) != null,
          waitingFor: 'the player to be told the quality',
        );
        expect(_qualityAskedOf(app, web: web), web ? 'row 1' : '480p30');
        await openSheet();
        final row = tester.widget<ListTile>(
          find.widgetWithText(ListTile, '480p30'),
        );
        expect(row.trailing, isNotNull);
      });
    });
  }

  testWidgets(
    'with another chat open, a quality is still saved for the channel '
    'that plays',
    (tester) async {
      await _watching(
        tester,
        qualities: ['720p60'],
        settings: {
          'persistChatTabs': true,
          'secondaryTabs': [
            {
              'channelId': '1002',
              'channelLogin': 'fern',
              'displayName': 'Fern',
            },
          ],
        },
        (app, screen) async {
          await tester.tap(find.widgetWithText(InputChip, 'Fern'));
          await screen.settle();
          await tester.tap(find.byIcon(Icons.settings));
          await screen.wait(const Duration(milliseconds: 500));
          await tester.tap(find.widgetWithText(ListTile, '720p60'));
          await screen.wait(const Duration(milliseconds: 500));

          final preferences = await SharedPreferences.getInstance();
          expect(preferences.getString('last_stream_quality_rowan'), '720p60');
          expect(preferences.getString('last_stream_quality_fern'), isNull);
        },
      );
    },
  );

  testWidgets('the picture-in-picture button asks the player for it', (
    tester,
  ) async {
    await _watching(tester, (app, screen) async {
      await screen.tapButton('Enter picture-in-picture');
      expect(app.phone.player.callsTo('enterPictureInPicture'), hasLength(1));
    });
  });

  testWidgets('full screen turns on and off with its button', (tester) async {
    await _watching(tester, size: phoneLandscape, (app, screen) async {
      await screen.tapButton('Enter fullscreen mode');
      expect(app.settings.fullScreen, isTrue);
      await screen.tapButton('Exit fullscreen mode');
      expect(app.settings.fullScreen, isFalse);
    });
  });

  testWidgets('the chat over the video turns on and off with its button', (
    tester,
  ) async {
    await _watching(
      tester,
      size: phoneLandscape,
      settings: {'fullScreen': true},
      (app, screen) async {
        await screen.tapButton('Show chat overlay');
        expect(app.settings.fullScreenChatOverlay, isTrue);
        await screen.tapButton('Hide chat overlay');
        expect(app.settings.fullScreenChatOverlay, isFalse);
      },
    );
  });

  testWidgets('tapping the viewers lists who is in chat', (tester) async {
    await _watching(tester, (app, screen) async {
      await tester.tap(find.text('1,234'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Filter chatters'), findsOneWidget);
    });
  });

  testWidgets('tapping the time live or the latency says what it is', (
    tester,
  ) async {
    await _watching(tester, settings: {'showLatency': true}, (
      app,
      screen,
    ) async {
      for (final (icon, meaning) in [
        (find.text('—'), 'How far the video is behind live'),
        (find.textContaining(RegExp(r'^\d+:\d\d:\d\d$')), 'Stream uptime'),
      ]) {
        expect(find.text(meaning), findsNothing);
        await tester.tap(icon);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text(meaning), findsOneWidget);
      }
    });
  });

  testWidgets('the time live counts from when the stream started', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final screen = ChannelScreen(tester, app);
      final started = DateTime.now().toUtc().subtract(
        const Duration(hours: 3, minutes: 30),
      );
      answerChannelInfo(
        app,
        stream: streamJson(startedAt: started.toIso8601String()),
      );
      await screen.open();
      await screen.play();
      expect(
        find.textContaining(RegExp(r'^3:(29|30|31):\d\d$')),
        findsOneWidget,
      );
    });
  });

  testWidgets("opening the list asks Twitch's page for its qualities again", (
    tester,
  ) async {
    await _watching(tester, web: true, qualities: ['Auto', '480p30'], (
      app,
      screen,
    ) async {
      final page = app.phone.webViews.latest;
      page.scripts.clear();
      await tester.tap(find.byIcon(Icons.settings));
      await screen.wait(const Duration(milliseconds: 500));
      expect(page.scripts.join(), contains('StreamQualities.postMessage'));

      page.post('StreamQualities', '["Auto", "480p30", "720p60"]');
      await tester.pump();
      expect(find.text('720p60'), findsOneWidget);
    });
  });

  testWidgets('new viewers and a new title show when the controls come back', (
    tester,
  ) async {
    await _watching(tester, (app, screen) async {
      answerChannelInfo(
        app,
        stream: streamJson(title: 'Watering the tree', viewers: 2000),
      );
      // Hides the controls, then shows them, which asks Twitch again.
      await screen.tapVideo();
      await screen.tapVideo();
      await tester.pumpUntil(
        () => screen.seesText('Watering the tree'),
        waitingFor: 'the new title',
      );
      expect(screen.seesText('2,000'), isTrue);
    });
  });
}

/// Opens a live channel, starts the video, and runs [body].
Future<void> _watching(
  WidgetTester tester,
  Future<void> Function(TestApp app, ChannelScreen screen) body, {
  bool web = false,
  Size size = phonePortrait,
  Map<String, dynamic> settings = const {},
  List<String> qualities = const [],
}) => withApp(tester, settings: {...settings, if (web) ...webPlayer}, (
  app,
) async {
  final screen = ChannelScreen(tester, app);
  answerChannelInfo(app, stream: streamJson());
  await screen.open(size: size);
  await screen.play(qualities: qualities);
  await body(app, screen);
});

/// The labels of the buttons over the video, from top to bottom.
List<String> _buttons(WidgetTester tester, ChannelScreen screen) => [
  for (final button
      in find
          .descendant(of: screen.overlay, matching: find.byType(IconButton))
          .evaluate())
    (button.widget as IconButton).tooltip ??
        button.findAncestorWidgetOfExactType<Tooltip>()?.message ??
        'no label',
];

final _time = RegExp(r'^\d+:\d\d:\d\d$');

/// The words over the video. The time live is always moving, so it only counts
/// as being there.
List<String> _texts(WidgetTester tester, ChannelScreen screen) => [
  for (final text in tester.widgetList<Text>(
    find.descendant(of: screen.overlay, matching: find.byType(Text)),
  ))
    _time.hasMatch(text.data!) ? 'time live' : text.data!,
];

/// Whether the player was told to [action], and nothing opposite.
bool _toldTo(TestApp app, String action, {required bool web}) => web
    ? app.phone.webViews.latest.scripts.last.endsWith('?.$action();')
    : app.phone.player.calls.last.method == action;

/// The quality last asked of the player, or the row picked on Twitch's page.
String? _qualityAskedOf(TestApp app, {required bool web}) {
  if (!web) {
    final call = app.phone.player.callsTo('setQuality').lastOrNull;
    return ((call?.arguments as Map?)?['quality'] as Map?)?['label'];
  }
  final pick = RegExp(r'inputs\[(\d+)\]\.click');
  final script = app.phone.webViews.latest.scripts
      .where(pick.hasMatch)
      .lastOrNull;
  return script == null ? null : 'row ${pick.firstMatch(script)!.group(1)}';
}

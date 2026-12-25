import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/video/native_video.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/records.dart';
import '../../../support/test_app.dart';
import '../channel_screen.dart';

const _useTheOtherPlayer =
    "or turn off Frosty's player in Settings, under Video.";

void main() {
  testWidgets('a live channel plays, with nothing over the picture', (
    tester,
  ) async {
    // Black that hides whatever the player shows before the first picture.
    final cover = find.descendant(
      of: find.byType(NativeVideo),
      matching: find.byWidgetPredicate(
        (widget) => widget is ColoredBox && widget.child is SizedBox,
      ),
    );
    await withApp(tester, (app) async {
      final screen = ChannelScreen(tester, app);
      answerChannelInfo(app, stream: streamJson());
      await screen.open();
      expect(screen.video, findsOneWidget);
      expect(cover, findsOneWidget);

      await screen.play();
      expect(cover, findsNothing);
      expect(app.phone.player.playing, contains('/channel/hls/rowan.m3u8'));
      expect(find.byIcon(Icons.tv_off_rounded), findsNothing);
      expect(find.byIcon(Icons.error_outline_rounded), findsNothing);
      expect(find.text('Audio only'), findsNothing);
    });
  });

  testWidgets(
    'an offline channel shows a crossed-out TV in place of a player',
    (tester) async {
      await withApp(tester, (app) async {
        final screen = ChannelScreen(tester, app);
        answerChannelInfo(app, channel: channelJson());
        await screen.open();
        expect(find.byIcon(Icons.tv_off_rounded), findsNothing);

        await screen.waitUntilOffline();
        expect(find.byIcon(Icons.tv_off_rounded), findsOneWidget);
        expect(screen.video, findsNothing);
        expect(screen.isSeen(screen.spinner), isFalse);
      });
    },
  );

  testWidgets('a player that fails says why, until a refresh', (tester) async {
    await withApp(tester, (app) async {
      final screen = ChannelScreen(tester, app);
      answerChannelInfo(app, stream: streamJson());
      await screen.open();
      await screen.play();

      app.phone.player.report('error', {'message': 'The picture is stuck.'});
      const reason = 'The video stopped. Tap refresh, $_useTheOtherPlayer';
      await tester.pumpUntil(
        () => screen.seesText(reason),
        waitingFor: 'the reason',
      );
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
      expect(screen.hasControls, isTrue);
      // The reason stays, and so does the way to try again.
      await tester.pump(const Duration(seconds: 20));
      expect(screen.seesText(reason), isTrue);
      expect(screen.hasControls, isTrue);

      await screen.tapButton('Refresh');
      expect(screen.seesText(reason), isFalse);
      screen.report(playing: true);
      await tester.pump();
    });
  });

  testWidgets('a failure with no reason points to the other player', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final screen = ChannelScreen(tester, app);
      answerChannelInfo(app, stream: streamJson());
      await screen.open();
      await screen.play();

      app.phone.player.report('error');
      const reason = 'The video stopped. Tap refresh, $_useTheOtherPlayer';
      await tester.pumpUntil(
        () => screen.seesText(reason),
        waitingFor: 'the reason',
      );
    });
  });

  testWidgets(
    'a stream that will not load is tried three more times, then says '
    'so',
    (tester) async {
      await withApp(tester, (app) async {
        final screen = ChannelScreen(tester, app);
        final player = app.phone.player;
        player.answers['load'] = PlatformException(code: 'FAKE-LOAD-FAILURE');
        answerChannelInfo(app, stream: streamJson());
        await screen.open();
        await tester.pump(const Duration(milliseconds: 10));
        player.report('isInitialized');

        const reason =
            "The video didn't load. Tap refresh, $_useTheOtherPlayer";
        for (var tries = 1; tries <= 4; tries++) {
          await tester.pumpUntil(
            () => player.callsTo('load').length == tries,
            waitingFor: 'try $tries',
          );
          await screen.settle();
          expect(screen.seesText(reason), tries == 4);
          await tester.pump(const Duration(seconds: 3));
        }
        expect(player.callsTo('load'), hasLength(4));
        expect(screen.hasControls, isTrue);
      });
    },
  );

  testWidgets('a refresh before anything has loaded starts a new player', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final screen = ChannelScreen(tester, app);
      answerChannelInfo(app, stream: streamJson());
      await screen.open();
      expect(screen.system.playerViews, 1);
      await screen.tapButton('Refresh');
      expect(screen.system.playerViews, 2);

      await screen.play();
      expect(screen.isSeen(screen.spinner), isFalse);
    });
  });

  testWidgets('a quality with no picture says audio only', (tester) async {
    await withApp(tester, (app) async {
      final screen = ChannelScreen(tester, app);
      answerChannelInfo(app, stream: streamJson());
      await screen.open();
      await screen.play(qualities: ['Audio only', '720p60']);

      Future<void> pick(String quality) async {
        await tester.tap(find.byIcon(Icons.settings));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.widgetWithText(ListTile, quality));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      }

      await pick('Audio only');
      expect(find.text('Audio only'), findsOneWidget);
      await pick('720p60');
      expect(find.text('Audio only'), findsNothing);

      // The stream ends while only the sound plays.
      await pick('Audio only');
      answerChannelInfo(app, channel: channelJson());
      await screen.tapVideo();
      await screen.tapVideo();
      await screen.waitUntilOffline();
      expect(find.byIcon(Icons.tv_off_rounded), findsOneWidget);
      expect(find.text('Audio only'), findsNothing);
    });
  });
}

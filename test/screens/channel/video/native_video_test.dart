import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/video/native_video.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/records.dart';
import '../../../support/test_app.dart';
import '../channel_screen.dart';

const _useTheOtherPlayer =
    "or turn off Frosty's player in Settings, under Video.";

/// The button in the middle of the video has nothing behind it but the black, and
/// [words] are below it.
void _expectNothingBehind(
  String button,
  ChannelScreen screen, {
  required String words,
}) {
  final icon = find.descendant(
    of: find.byTooltip(button),
    matching: find.byType(Icon),
  );
  final middle = screen.tester.getRect(icon);
  for (final each
      in find
          .descendant(of: find.byType(NativeVideo), matching: find.byType(Icon))
          .evaluate()) {
    final behind = screen.tester.getRect(find.byWidget(each.widget));
    expect(behind.overlaps(middle), isFalse, reason: '${each.widget}');
  }
  // The arrow and the bars fill the middle two thirds of the icon.
  final drawn = middle.deflate(middle.height / 6);
  final text = screen.tester.getRect(find.text(words));
  expect(text.top, greaterThanOrEqualTo(drawn.bottom));
}

/// How far [words] stand out with [picture] in the video. From 4.5 on, small
/// ones are easy to read.
double _contrast(WidgetTester tester, Finder words, Color picture) {
  var behind = picture;
  // What lies between the picture and the words, from the back to the front.
  for (final each
      in find
          .descendant(
            of: find.byType(NativeVideo),
            matching: find.byType(ColoredBox),
          )
          .evaluate()
          .skip(1)) {
    behind = Color.alphaBlend((each.widget as ColoredBox).color, behind);
  }
  final color = tester.widget<Text>(words).style!.color!;
  final light = [
    Color.alphaBlend(color, behind).computeLuminance(),
    behind.computeLuminance(),
  ]..sort();
  return (light.last + 0.05) / (light.first + 0.05);
}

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
      expect(find.text('Audio Only'), findsNothing);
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

  testWidgets('a player that keeps failing says why, until a refresh', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final screen = ChannelScreen(tester, app);
      answerChannelInfo(app, stream: streamJson());
      await screen.open();
      await screen.play();

      await screen.breakForGood();
      const reason = 'The video stopped. Tap refresh, $_useTheOtherPlayer';
      await tester.pumpUntil(
        () => screen.seesText(reason),
        waitingFor: 'the reason',
      );
      expect(screen.hasControls, isTrue);
      _expectNothingBehind('Play', screen, words: reason);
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

  testWidgets('the words over a stopped video read on any picture', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final screen = ChannelScreen(tester, app);
      answerChannelInfo(app, stream: streamJson());
      await screen.open();
      await screen.play();
      await screen.breakForGood();

      final words = find.textContaining('The video stopped.');
      for (final picture in [Colors.white, Colors.grey, Colors.black]) {
        expect(
          _contrast(tester, words, picture),
          greaterThanOrEqualTo(4.5),
          reason: '$picture',
        );
      }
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
        _expectNothingBehind('Play', screen, words: reason);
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
      await screen.play(qualities: ['Audio Only', '720p60']);

      Future<void> pick(String quality) async {
        await tester.tap(find.byIcon(Icons.settings));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.widgetWithText(ListTile, quality));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      }

      await pick('Audio Only');
      expect(find.text('Audio Only'), findsOneWidget);
      _expectNothingBehind('Pause', screen, words: 'Audio Only');
      expect(
        _contrast(tester, find.text('Audio Only'), Colors.white),
        greaterThanOrEqualTo(4.5),
      );
      await pick('720p60');
      expect(find.text('Audio Only'), findsNothing);

      // The stream ends while only the sound plays.
      await pick('Audio Only');
      answerChannelInfo(app, channel: channelJson());
      await screen.tapVideo();
      await screen.tapVideo();
      await screen.waitUntilOffline();
      expect(find.byIcon(Icons.tv_off_rounded), findsOneWidget);
      expect(find.text('Audio Only'), findsNothing);
    });
  });
}

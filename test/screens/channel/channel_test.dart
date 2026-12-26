import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/chat/stores/chat_tabs_store.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_bottom_bar.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_message.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_tabs.dart';
import 'package:frosty/screens/channel/video/stream_info_bar.dart';
import 'package:frosty/widgets/chat_input/chat_text_field.dart';
import 'package:frosty/widgets/frosty_notification.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/cases.dart';
import '../../support/fake_emotes.dart';
import '../../support/fake_player.dart';
import '../../support/fake_web_view.dart';
import '../../support/records.dart';
import '../../support/status_bar.dart';
import '../../support/test_app.dart';
import 'channel_screen.dart';

const _sizes = {
  'phone upright': phonePortrait,
  'phone sideways': phoneLandscape,
  'tablet upright': tabletPortrait,
  'tablet sideways': tabletLandscape,
  'square': Size(700, 700),
};

const _pullHint = 'Swipe down to enter picture-in-picture';

void main() {
  runWidgetCases('channel/layout', (tester, c) async {
    final size = _sizes[c.given['screen']]!;
    await _watching(tester, size: size, settings: c.given['settings'], (
      app,
      screen,
    ) async {
      expect(_place(screen, screen.video, size), c.then['video']);
      expect(_place(screen, screen.chat, size), c.then['chat']);
      if (c.then['chatShare'] case final num share) {
        expect(
          tester.getSize(screen.chat).width / size.width,
          closeTo(share, 0.001),
        );
      }
      expect(screen.divider.evaluate().isNotEmpty, c.then['divider']);
      expect(screen.system.bars.last, c.then['systemBars']);
    });
  });

  runWidgetCases('channel/camera_cutout', (tester, c) async {
    const cutout = 44.0;
    final size = _sizes[c.given['screen']]!;
    tester.view.padding = size.width > size.height
        ? const FakeViewPadding(left: cutout, right: cutout)
        : const FakeViewPadding(top: cutout);

    await _watching(tester, size: size, settings: c.given['settings'], (
      app,
      screen,
    ) async {
      final used = [screen.video, screen.chat]
          .where(screen.isSeen)
          .map(tester.getRect)
          .reduce((all, each) => all.expandToInclude(each));
      expect([
        if (used.left >= cutout) 'left',
        if (used.right <= size.width - cutout) 'right',
        if (used.top >= cutout) 'top',
      ], c.then['clearOf']);
    });
  });

  runWidgetCases('channel/swipe_to_picture_in_picture', (tester, c) async {
    await _opened(
      tester,
      size: c.given['phone'] == 'sideways' ? phoneLandscape : phonePortrait,
      settings: c.given['settings'],
      (app, screen) async {
        switch (c.given['video']) {
          case 'playing':
            await screen.play();
          case 'paused':
            await screen.play();
            screen.report(playing: false);
          case 'in picture-in-picture':
            await screen.play();
            app.phone.player.reportPip(started: true);
        }
        await tester.pump();

        TestGesture? finger;
        for (final step in c.when) {
          if (step['flick'] case final num speed) {
            await tester.flingFrom(
              screen.emptySpot,
              Offset(0, 70.0 * speed.sign),
              speed.abs().toDouble(),
            );
          } else if (step['wait'] case final num seconds) {
            await screen.wait(Duration(seconds: seconds.toInt()));
          } else if (step['video'] case final String now) {
            await _change(app, screen, to: now);
          } else if (step['letGoAt'] case final num speed) {
            await _letGoAt(finger!, speed.toDouble());
            finger = null;
          } else if (step['letGo'] == true) {
            await finger!.up();
            finger = null;
          } else {
            if (finger == null) {
              finger = await tester.startGesture(screen.emptySpot);
              // The first stretch only shows that this is a pull, not a tap.
              await finger.moveBy(const Offset(0, 40));
            }
            await finger.moveBy(Offset(0, (step['pull'] as num).toDouble()));
          }
          await tester.pump(const Duration(milliseconds: 100));
        }

        expect(
          app.phone.player.callsTo('enterPictureInPicture'),
          hasLength(c.then['opens'] ? 1 : 0),
        );
        expect(app.phone.system.haptics, c.then['vibrations']);
        await screen.wait(const Duration(seconds: 1));
        expect(screen.seesText(_pullHint), isFalse);
      },
    );
  });

  testWidgets('pulling the video down moves it and says what it does, and '
      'letting go early puts it back', (tester) async {
    await _watching(tester, (app, screen) async {
      final home = tester.getCenter(screen.video);
      final finger = await tester.startGesture(screen.emptySpot);
      await finger.moveBy(const Offset(0, 40));
      await finger.moveBy(const Offset(0, 50));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(screen.seesText(_pullHint), isTrue);
      expect(tester.getCenter(screen.video).dy, greaterThan(home.dy));

      await finger.up();
      await screen.wait(const Duration(seconds: 1));
      expect(screen.seesText(_pullHint), isFalse);
      expect(tester.getCenter(screen.video), home);
    });
  });

  testWidgets('a video that pauses while it is pulled down goes back, and its '
      'buttons work', (tester) async {
    await _watching(tester, (app, screen) async {
      final home = tester.getCenter(screen.video);
      final finger = await tester.startGesture(screen.emptySpot);
      await finger.moveBy(const Offset(0, 40));
      await finger.moveBy(const Offset(0, 90));
      screen.report(playing: false);
      await tester.pump();

      await finger.up();
      await screen.wait(const Duration(seconds: 1));
      expect(screen.seesText(_pullHint), isFalse);
      expect(tester.getCenter(screen.video), home);
      expect(app.phone.player.callsTo('enterPictureInPicture'), isEmpty);
      await screen.tapButton('Play');
      expect(app.phone.player.callsTo('play'), hasLength(1));
    });
  });

  for (final (what, change) in [
    (
      'the phone is turned',
      (TestApp _, ChannelScreen screen) => screen.resize(phonePortrait),
    ),
    (
      'full screen comes on',
      (TestApp app, ChannelScreen screen) async {
        app.settings.fullScreen = true;
        await screen.settle();
      },
    ),
  ]) {
    testWidgets('a video pulled down while $what goes back', (tester) async {
      await _watching(tester, size: phoneLandscape, (app, screen) async {
        final finger = await tester.startGesture(screen.emptySpot);
        await finger.moveBy(const Offset(0, 40));
        await finger.moveBy(const Offset(0, 50));
        await tester.pump();
        await change(app, screen);
        await screen.wait(const Duration(seconds: 1));
        expect(screen.seesText(_pullHint), isFalse);
        expect(tester.getTopLeft(screen.video).dy, 0);
        await finger.up();
        await screen.wait(const Duration(seconds: 1));
        expect(tester.getTopLeft(screen.video).dy, 0);
      });
    });
  }

  testWidgets('the video can be caught while it goes back', (tester) async {
    await _watching(tester, (app, screen) async {
      final home = tester.getCenter(screen.video).dy;
      double down() => tester.getCenter(screen.video).dy - home;
      final spot = screen.emptySpot;
      final first = await tester.startGesture(spot);
      await first.moveBy(const Offset(0, 40));
      await first.moveBy(const Offset(0, 70));
      await first.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final caughtAt = down();
      expect(caughtAt, greaterThan(20));

      final second = await tester.startGesture(spot);
      await second.moveBy(const Offset(0, 40));
      await second.moveBy(const Offset(0, 10));
      await tester.pump();
      expect(down(), closeTo(caughtAt + 10, 1));
      await second.up();
      await screen.wait(const Duration(seconds: 1));
      expect(down(), 0);
    });
  });

  group('which player', () {
    testWidgets('the native player is used at first', (tester) async {
      await _watching(tester, (app, screen) async {
        expect(app.phone.webViews.all, isEmpty);
        expect(app.phone.player.playing, isNotNull);
      });
    });

    testWidgets("Twitch's web player is used when the native one is off", (
      tester,
    ) async {
      await _watching(tester, settings: webPlayer, (app, screen) async {
        expect(findWebView(), findsOneWidget);
        expect(app.phone.player.calls, isEmpty);
      });
    });

    testWidgets('changing the player counts from the next channel on', (
      tester,
    ) async {
      await _watching(tester, (app, screen) async {
        app.settings.useNativePlayer = false;
        await screen.settle();
        expect(findWebView(), findsNothing);

        await screen.goBack();
        await screen.openAnother(id: '1001', name: 'Rowan');
        expect(findWebView(), findsOneWidget);
      });
    });

    testWidgets('in full screen with chat hidden, its messages wait to be '
        'drawn', (tester) async {
      await _watching(
        tester,
        size: phoneLandscape,
        settings: {'fullScreen': true},
        (app, screen) async {
          await screen.connectChat();
          final server = app.sockets.chat.latest;
          server.send('${chatLine('Good morning', channel: 'rowan')}\r\n');
          await tester.pumpUntilCaughtUp(server);
          await screen.settle();
          final message = find.byType(ChatMessage, skipOffstage: false);
          expect(message, findsNothing);

          app.settings.fullScreenChatOverlay = true;
          await screen.settle();
          expect(screen.isSeen(find.textContaining('Good morning')), isTrue);
        },
      );
    });

    for (final (name, settings) in [
      ('native', <String, dynamic>{}),
      ('web', webPlayer),
    ]) {
      testWidgets('turning the phone and going full screen never restarts the '
          '$name player or the chat', (tester) async {
        await _watching(tester, settings: settings, (app, screen) async {
          await screen.connectChat();
          await screen.resize(phoneLandscape);
          app.settings.fullScreen = true;
          await screen.settle();
          app.settings.fullScreen = false;
          await screen.settle();
          await screen.resize(phonePortrait);

          expect(screen.isSeen(screen.video), isTrue);
          final loads = name == 'web'
              ? app.phone.webViews.latest.loaded.length
              : app.phone.player.callsTo('load').length;
          expect(loads, 1);
          if (name == 'native') expect(screen.system.playerViews, 1);
          expect(app.sockets.chat.attempts, 1);
        });
      });
    }
  });

  group('controls over the video', () {
    testWidgets('a tap hides them, and another shows them for five seconds', (
      tester,
    ) async {
      await _watching(tester, (app, screen) async {
        expect(screen.hasControls, isTrue);
        await screen.tapVideo();
        expect(screen.hasControls, isFalse);

        await screen.tapVideo();
        expect(screen.hasControls, isTrue);
        // The tap itself took 600 ms.
        await tester.pump(const Duration(milliseconds: 4300));
        expect(screen.hasControls, isTrue);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
        expect(screen.hasControls, isFalse);
      });
    });

    testWidgets('hidden, they ask for no more frames', (tester) async {
      await _watching(tester, (app, screen) async {
        await screen.tapVideo();
        await screen.settle();

        var frames = 0;
        for (var i = 0; i < 60; i++) {
          if (tester.binding.hasScheduledFrame) frames++;
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(frames, 0);

        await screen.tapVideo();
        // Long enough for the live dot to come to rest.
        await screen.wait(const Duration(seconds: 4));
        expect(screen.hasControls, isTrue);
        expect(tester.binding.hasScheduledFrame, isFalse);
      });
    });

    testWidgets('a tap where a hidden button is only shows them', (
      tester,
    ) async {
      await _watching(tester, (app, screen) async {
        final pause = tester.getCenter(find.byTooltip('Pause'));
        await screen.tapVideo();
        app.phone.player.calls.clear();

        await tester.tapAt(pause);
        await screen.wait(const Duration(milliseconds: 300));
        expect(screen.hasControls, isTrue);
        expect(app.phone.player.callsTo('pause'), isEmpty);
      });
    });

    testWidgets('they stay while the video is paused', (tester) async {
      await _watching(tester, (app, screen) async {
        screen.report(playing: false);
        await tester.pump();
        await screen.tapVideo();
        expect(screen.hasControls, isTrue);
        await tester.pump(const Duration(minutes: 1));
        await tester.pump();
        expect(screen.hasControls, isTrue);

        screen.report(playing: true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(screen.hasControls, isFalse);
      });
    });

    testWidgets('they stay while the video loads', (tester) async {
      await _opened(tester, (app, screen) async {
        await tester.pump(const Duration(seconds: 6));
        await tester.pump();
        expect(screen.isSeen(screen.spinner), isTrue);
        expect(screen.hasControls, isTrue);
        await screen.tapVideo();
        expect(screen.hasControls, isTrue);
      });
    });

    testWidgets('they stay on an offline channel', (tester) async {
      await withApp(tester, (app) async {
        final screen = ChannelScreen(tester, app);
        answerChannelInfo(app, channel: channelJson());
        await screen.open();
        await screen.waitUntilOffline();
        await tester.pump(const Duration(seconds: 20));
        await tester.pump();
        expect(screen.hasControls, isTrue);
        await screen.tapVideo();
        expect(screen.hasControls, isTrue);
      });
    });

    testWidgets('sideways, tapping twice turns full screen on and off', (
      tester,
    ) async {
      await _watching(tester, size: phoneLandscape, (app, screen) async {
        await screen.doubleTapVideo();
        expect(app.settings.fullScreen, isTrue);
        await screen.doubleTapVideo();
        expect(app.settings.fullScreen, isFalse);
      });
    });

    testWidgets('sideways, tapping a paused video twice halfway down turns on '
        'full screen', (tester) async {
      await _watching(tester, size: phoneLandscape, (app, screen) async {
        screen.report(playing: false);
        await tester.pump();
        await screen.doubleTapVideo(spot: screen.middle);
        expect(app.settings.fullScreen, isTrue);
      });
    });

    testWidgets('sideways, tapping a playing video twice halfway down turns '
        'on full screen', (tester) async {
      await _watching(tester, size: phoneLandscape, (app, screen) async {
        await screen.doubleTapVideo(spot: screen.middle);
        expect(app.settings.fullScreen, isTrue);
      });
    });

    testWidgets('upright, tapping twice only hides and shows them', (
      tester,
    ) async {
      await _watching(tester, (app, screen) async {
        await screen.tapVideo();
        expect(screen.hasControls, isFalse);
        await screen.doubleTapVideo();
        expect(screen.hasControls, isFalse);
        await screen.tapVideo();
        expect(screen.hasControls, isTrue);
        expect(app.settings.fullScreen, isFalse);
      });
    });

    testWidgets("holding the video puts the app's controls away", (
      tester,
    ) async {
      await _watching(tester, settings: {'toggleableOverlay': true}, (
        app,
        screen,
      ) async {
        await screen.holdVideo();
        expect(screen.overlay, findsNothing);
        expect(app.settings.showOverlay, isFalse);
        expect(app.phone.system.haptics, ['mediumImpact']);
      });
    });

    for (final (where, size, settings) in [
      ('', phonePortrait, <String, dynamic>{}),
      (' in full screen', phoneLandscape, {'fullScreen': true}),
    ]) {
      testWidgets('holding the native player again$where brings them back', (
        tester,
      ) async {
        await _watching(
          tester,
          size: size,
          settings: {'toggleableOverlay': true, ...settings},
          (app, screen) async {
            await screen.holdVideo();
            expect(screen.overlay, findsNothing);
            await screen.holdVideo();
            expect(app.settings.showOverlay, isTrue);
            expect(screen.hasControls, isTrue);
          },
        );
      });
    }

    testWidgets('with them off, tapping the native player twice still leaves '
        'full screen', (tester) async {
      await _watching(
        tester,
        size: phoneLandscape,
        settings: {'showOverlay': false, 'fullScreen': true},
        (app, screen) async {
          await screen.doubleTapVideo();
          expect(app.settings.fullScreen, isFalse);
        },
      );
    });

    testWidgets("with them off, touches on Twitch's own page are left to it", (
      tester,
    ) async {
      await _watching(
        tester,
        size: phoneLandscape,
        settings: {
          ...webPlayer,
          'showOverlay': false,
          'toggleableOverlay': true,
        },
        (app, screen) async {
          await screen.doubleTapVideo();
          await screen.holdVideo();
          expect(app.settings.fullScreen, isFalse);
          expect(app.settings.showOverlay, isFalse);
        },
      );
    });

    testWidgets('holding the video does nothing unless it is turned on', (
      tester,
    ) async {
      await _watching(tester, (app, screen) async {
        await screen.holdVideo();
        expect(app.settings.showOverlay, isTrue);
        expect(screen.hasControls, isTrue);
        expect(app.phone.system.haptics, isEmpty);
      });
    });

    testWidgets('a sign shows while the video loads and goes once it plays', (
      tester,
    ) async {
      await _opened(tester, (app, screen) async {
        expect(screen.isSeen(screen.spinner), isTrue);
        await screen.play();
        expect(screen.isSeen(screen.spinner), isFalse);
      });
    });

    testWidgets('once the video plays, the hidden sign takes no battery', (
      tester,
    ) async {
      // The app's own controls have a live dot that always moves.
      await _watching(tester, settings: {'showOverlay': false}, (
        app,
        screen,
      ) async {
        await screen.connectChat();
        await screen.settle();
        expect(tester.hasRunningAnimations, isFalse);
      });
    });

    testWidgets('the sign shows in full screen too', (tester) async {
      await _opened(
        tester,
        size: phoneLandscape,
        settings: {'fullScreen': true},
        (app, screen) async {
          expect(screen.isSeen(screen.spinner), isTrue);
          await screen.play();
          expect(screen.isSeen(screen.spinner), isFalse);
        },
      );
    });
  });

  group('the line between video and chat', () {
    for (final (where, settings, towardVideo) in [
      ('on the right', <String, dynamic>{}, -1),
      ('on the left', {'landscapeChatLeftSide': true}, 1),
      (
        'over the video',
        {'fullScreen': true, 'fullScreenChatOverlay': true},
        -1,
      ),
      (
        'over the left of the video',
        {
          'fullScreen': true,
          'fullScreenChatOverlay': true,
          'landscapeChatLeftSide': true,
        },
        1,
      ),
    ]) {
      testWidgets('dragging it resizes a chat $where and saves the width', (
        tester,
      ) async {
        await _watching(
          tester,
          size: tabletLandscape,
          settings: {...settings, 'chatWidth': 0.3},
          (app, screen) async {
            Future<void> drag(double share) => tester.dragFrom(
              tester.getCenter(screen.divider),
              Offset(tabletLandscape.width * share * towardVideo, 0),
              // The first stretch would otherwise be lost to finding out that
              // this is a drag.
              touchSlopX: 0,
            );
            double shown() =>
                tester.getSize(screen.chat).width / tabletLandscape.width;

            _expectLineAtChatEdge(screen);
            await drag(0.1);
            await screen.settle();
            expect(shown(), closeTo(0.4, 0.001));
            _expectLineAtChatEdge(screen);
            expect(app.settings.toJson()['chatWidth'], closeTo(0.4, 0.001));

            await drag(0.5);
            await screen.settle();
            expect(shown(), closeTo(0.6, 0.001));
            await drag(-0.7);
            await screen.settle();
            expect(shown(), closeTo(0.2, 0.001));
            expect(app.settings.toJson()['chatWidth'], closeTo(0.2, 0.001));

            // Any other change slides again, now that no finger leads it.
            app.settings.chatWidth = 0.4;
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            expect(shown(), inExclusiveRange(0.21, 0.39));
            await screen.settle();
            expect(shown(), closeTo(0.4, 0.001));
          },
        );
      });
    }

    for (final (where, settings) in [
      ('beside the video', <String, dynamic>{}),
      ('over the video', {'fullScreen': true, 'fullScreenChatOverlay': true}),
    ]) {
      testWidgets('a chat $where keeps up with the finger', (tester) async {
        await _watching(
          tester,
          size: tabletLandscape,
          settings: {...settings, 'chatWidth': 0.3},
          (app, screen) async {
            final finger = await tester.startGesture(
              tester.getCenter(screen.divider),
            );
            await finger.moveBy(const Offset(-40, 0));
            await tester.pump();
            final start = tester.getCenter(screen.divider).dx;
            for (var moves = 1; moves <= 3; moves++) {
              await finger.moveBy(const Offset(-50, 0));
              await tester.pump();
              expect(
                tester.getCenter(screen.divider).dx,
                closeTo(start - 50 * moves, 0.5),
              );
              _expectLineAtChatEdge(screen);
            }
            await finger.up();
          },
        );
      });
    }

    testWidgets('it stays at the edge of the chat beside a camera cutout', (
      tester,
    ) async {
      tester.view.padding = const FakeViewPadding(left: 44, right: 44);
      await _watching(
        tester,
        size: phoneLandscape,
        settings: {'chatWidth': 0.45},
        (app, screen) async => _expectLineAtChatEdge(screen),
      );
    });

    testWidgets('its handle comes and goes with the controls', (tester) async {
      await _watching(tester, size: phoneLandscape, (app, screen) async {
        expect(screen.divider, paints..rrect());
        await screen.tapVideo();
        expect(screen.divider, isNot(paints..rrect()));
      });
    });

    testWidgets('over the video its handle comes and goes too', (tester) async {
      await _watching(
        tester,
        size: phoneLandscape,
        settings: {'fullScreen': true, 'fullScreenChatOverlay': true},
        (app, screen) async {
          expect(screen.divider, paints..rrect());
          await screen.tapVideo();
          expect(screen.divider, isNot(paints..rrect()));
        },
      );
    });

    for (final (where, settings) in [
      ('beside the video', <String, dynamic>{}),
      ('over the video', {'fullScreen': true, 'fullScreenChatOverlay': true}),
    ]) {
      testWidgets('writing in a narrow chat $where makes it half the screen, '
          'until a touch on the line or the video puts the keyboard away', (
        tester,
      ) async {
        await _watching(
          tester,
          size: phoneLandscape,
          settings: settings,
          signedIn: true,
          (app, screen) async {
            double shown() =>
                tester.getSize(screen.chat).width / phoneLandscape.width;
            await screen.connectChat();
            expect(shown(), closeTo(0.2, 0.001));

            await screen.tapButton('Enter a message');
            expect(shown(), closeTo(0.5, 0.001));
            _expectLineAtChatEdge(screen);
            await screen.tapVideo();
            await screen.settle();
            expect(shown(), closeTo(0.2, 0.001));

            await screen.tapButton('Enter a message');
            expect(shown(), closeTo(0.5, 0.001));
            final finger = await tester.startGesture(
              tester.getCenter(screen.divider),
            );
            await screen.settle();
            expect(tester.testTextInput.isVisible, isFalse);
            expect(shown(), closeTo(0.2, 0.001));
            expect(app.settings.chatWidth, 0.2);
            await finger.up();
          },
        );
      });
    }

    testWidgets('beside the widest chat, the time live and the viewers still '
        'fit over the video of a sideways phone', (tester) async {
      final started = DateTime.now().subtract(const Duration(hours: 3));
      await withApp(tester, settings: {'chatWidth': 0.6}, (app) async {
        final screen = ChannelScreen(tester, app);
        answerChannelInfo(
          app,
          stream: streamJson(startedAt: started.toUtc().toIso8601String()),
        );
        await screen.open(size: phoneLandscape);
        await screen.play();
        expect(tester.takeException(), isNull);
        final viewers = tester.getRect(find.text('1,234'));
        final next = tester.getRect(find.byTooltip('Enter picture-in-picture'));
        expect(viewers.width, greaterThan(0));
        expect(viewers.right, lessThanOrEqualTo(next.left));
      });
    });
  });

  group('chat', () {
    testWidgets('it stays connected while full screen hides it', (
      tester,
    ) async {
      await _watching(tester, size: phoneLandscape, (app, screen) async {
        await screen.connectChat();
        await screen.tapButton('Enter fullscreen mode');
        expect(screen.isSeen(screen.chat), isFalse);
        expect(app.sockets.chat.latest.isOpen, isTrue);

        await screen.tapButton('Show chat overlay');
        expect(screen.isSeen(screen.chat), isTrue);
        expect(app.sockets.chat.attempts, 1);
      });
    });

    // A chat narrower than 0.3 has a button there instead of the text field, so
    // the keyboard goes away.
    testWidgets('with a wide chat, turning the phone while writing keeps the '
        'keyboard and the words', (tester) async {
      await _watching(tester, settings: {'chatWidth': 0.45}, signedIn: true, (
        app,
        screen,
      ) async {
        await screen.openKeyboard();
        tester.testTextInput.enterText('hello there');
        await tester.pump();
        await screen.resize(phoneLandscape);
        await screen.settle();
        expect(tester.testTextInput.isVisible, isTrue);
        expect(
          tester
              .widget<ChatTextField>(find.byType(ChatTextField))
              .controller
              .text,
          'hello there',
        );
      });
    });

    testWidgets('over the video it is light on dark, even on a light phone', (
      tester,
    ) async {
      await _watching(
        tester,
        size: phoneLandscape,
        settings: {'fullScreenChatOverlay': true},
        (app, screen) async {
          Brightness look() =>
              Theme.of(tester.element(find.byType(ChatBottomBar))).brightness;
          expect(look(), Brightness.light);
          await screen.tapButton('Enter fullscreen mode');
          expect(look(), Brightness.dark);
        },
      );
    });

    testWidgets('a notice shows over it, and can be closed or goes by itself', (
      tester,
    ) async {
      await _watching(tester, (app, screen) async {
        final close = find.byTooltip('Dismiss');
        Future<void> askToWrite() async {
          await tester.tap(find.byType(ChatTextField), warnIfMissed: false);
          await screen.wait(const Duration(milliseconds: 300));
        }

        expect(close, findsNothing);
        await askToWrite();
        expect(find.text('Log in to chat'), findsNWidgets(2));
        await screen.tapButton('Dismiss');
        expect(close, findsNothing);

        await askToWrite();
        expect(close, findsOneWidget);
        await screen.wait(const Duration(milliseconds: 5300));
        expect(close, findsNothing);
      });
    });

    group('a notice', () {
      const notSent = "Your message wasn't sent. It's still in the text box.";

      ChatTabsStore storeOf(WidgetTester tester) =>
          tester.widget<ChatTabs>(find.byType(ChatTabs)).chatTabsStore;

      Future<Rect> show(WidgetTester tester, ChannelScreen screen) async {
        storeOf(tester).activeChatStore.updateNotification(notSent);
        await screen.wait(const Duration(milliseconds: 300));
        return tester.getRect(find.byType(FrostyNotification));
      }

      for (final MapEntry(key: where, value: size) in {
        'upright': phonePortrait,
        'sideways': phoneLandscape,
      }.entries) {
        for (final showVideo in [true, false]) {
          final settings = {'showVideo': showVideo};
          final how = '$where with the video ${showVideo ? 'on' : 'off'}';

          testWidgets('is right below the tabs of two chats, $how', (
            tester,
          ) async {
            await _opened(tester, size: size, settings: settings, (
              app,
              screen,
            ) async {
              storeOf(tester).addTab(
                channelId: '1002',
                channelLogin: 'fern',
                displayName: 'Fern',
              );
              await screen.settle();
              final notice = await show(tester, screen);

              final tabs = tester.getRect(find.byType(ReorderableListView));
              expect(notice.top, tabs.bottom);
              await tester.tap(find.widgetWithText(InputChip, 'Rowan'));
              expect(storeOf(tester).activeTabIndex, 0);
              await screen.settle();
            });
          });

          testWidgets('is at the top of a chat on its own, $how', (
            tester,
          ) async {
            tester.view.padding = const FakeViewPadding(top: 44);
            await _opened(tester, size: size, settings: settings, (
              app,
              screen,
            ) async {
              final notice = await show(tester, screen);
              final chat = tester.getRect(screen.chat);
              final title = !showVideo && size == phonePortrait
                  ? 44 + kToolbarHeight
                  : 0;
              expect(notice.top, chat.top + title);
            });
          });
        }
      }

      testWidgets('is right below the channels of a shared chat', (
        tester,
      ) async {
        await withApp(tester, (app) async {
          final screen = ChannelScreen(tester, app);
          answerChannelInfo(app, stream: streamJson());
          answerChannelInfo(
            app,
            channel: channelJson(),
            login: 'fern',
            id: '1002',
          );
          answerSharedChat(app.http, ['1001', '1002']);
          await screen.open();
          await screen.connectChat();
          app.sockets.chat.latest.send(
            '${chatLine('hello', channel: 'rowan', tags: {'source-room-id': '1001'})}\r\n',
          );
          await tester.pumpUntil(
            () => find.byType(InputChip).evaluate().length == 2,
            waitingFor: 'the channels',
          );
          final notice = await show(tester, screen);
          final tabs = tester.getRect(find.byType(ReorderableListView));
          expect(notice.top, tabs.bottom);
        });
      });
    });

    testWidgets('a tap on the video closes the emote menu, and only that', (
      tester,
    ) async {
      await _watching(tester, signedIn: true, (app, screen) async {
        await screen.openEmoteMenu();
        await screen.tapVideo();
        expect(screen.hasEmoteMenu, isFalse);
        expect(screen.hasControls, isTrue);
      });
    });

    testWidgets('a tap on the video puts the keyboard away, and only that', (
      tester,
    ) async {
      await _watching(tester, signedIn: true, (app, screen) async {
        await screen.openKeyboard();
        await screen.tapVideo();
        expect(tester.testTextInput.isVisible, isFalse);
        expect(screen.hasControls, isTrue);

        await screen.tapVideo();
        expect(screen.hasControls, isFalse);
      });
    });
  });

  group('with the video off', () {
    const chatOnly = {'showVideo': false};

    testWidgets('the clock and battery stay readable when the phone turns '
        'dark', (tester) async {
      await _opened(
        tester,
        settings: chatOnly,
        (app, screen) => expectReadableStatusBar(tester),
      );
    });


    testWidgets('the top says who is live, with a way back', (tester) async {
      await _opened(tester, settings: chatOnly, (app, screen) async {
        await tester.pumpUntil(
          () => screen.seesText('Planting a tree'),
          waitingFor: 'Twitch to say who is live',
        );
        for (final text in ['Rowan', '1,234', 'Gardening']) {
          expect(screen.seesText(text), isTrue);
        }
        expect(find.text('Offline'), findsNothing);

        await screen.tapButton('Back');
        await screen.wait(const Duration(milliseconds: 500));
        expect(find.text('Home'), findsOneWidget);
      });
    });

    testWidgets('the top says who is offline, and their last title and game', (
      tester,
    ) async {
      await withApp(tester, settings: chatOnly, (app) async {
        final screen = ChannelScreen(tester, app);
        answerChannelInfo(app, channel: channelJson(title: 'Back on Friday'));
        await screen.open();
        await screen.waitUntilOffline();
        for (final text in [
          'Rowan',
          'Back on Friday',
          'Offline',
          'Gardening',
        ]) {
          expect(screen.seesText(text), isTrue, reason: text);
        }
      });
    });

    testWidgets('a notice shows below the title', (tester) async {
      tester.view.padding = const FakeViewPadding(top: 44);
      await _opened(tester, settings: chatOnly, (app, screen) async {
        await tester.tap(find.byType(ChatTextField), warnIfMissed: false);
        await screen.wait(const Duration(milliseconds: 300));
        expect(
          tester.getRect(find.byTooltip('Dismiss')).top,
          greaterThanOrEqualTo(tester.getRect(find.byTooltip('Back')).bottom),
        );
      });
    });

    testWidgets('a channel nobody could ask about is not called offline', (
      tester,
    ) async {
      await withApp(tester, settings: chatOnly, (app) async {
        final screen = ChannelScreen(tester, app);
        answerChannelInfo(app);
        await screen.open();
        await screen.wait(const Duration(seconds: 2));
        expect(screen.seesText('Rowan'), isTrue);
        expect(screen.seesText('Offline'), isFalse);
      });
    });

    testWidgets('nothing plays, and turning it on starts the video', (
      tester,
    ) async {
      await _opened(tester, settings: chatOnly, (app, screen) async {
        await tester.pump(const Duration(seconds: 1));
        expect(app.phone.player.calls, isEmpty);
        expect(screen.overlay, findsNothing);

        app.settings.showVideo = true;
        await screen.settle();
        await screen.play();
        expect(app.phone.player.playing, isNotNull);
      });
    });
  });

  group('a shared chat puts a ring around the picture', () {
    for (final (where, isLive, settings) in [
      ('over a live video', true, <String, dynamic>{}),
      ('on an offline channel', false, <String, dynamic>{}),
      ('with the video off', false, {'showVideo': false}),
    ]) {
      testWidgets(where, (tester) async {
        await withApp(tester, settings: settings, (app) async {
          final screen = ChannelScreen(tester, app);
          answerChannelInfo(
            app,
            stream: isLive ? streamJson() : null,
            channel: isLive ? null : channelJson(),
          );
          await screen.open();
          isLive ? await screen.play() : await screen.waitUntilOffline();
          await screen.connectChat();

          final ring = paints..circle(style: PaintingStyle.stroke);
          final title = find.byType(StreamInfoBar);
          expect(title, isNot(ring));

          app.sockets.chat.latest.send(
            '${chatLine('hello', channel: 'rowan', tags: {'source-room-id': '3003'})}\r\n',
          );
          await tester.pumpUntilCaughtUp(app.sockets.chat.latest);
          await screen.settle();
          expect(title, ring);
        });
      });
    }
  });

  group('back', () {
    testWidgets("the phone's back leaves the channel", (tester) async {
      await _watching(tester, (app, screen) async {
        await screen.goBack();
        _expectHome(screen);
      });
    });

    testWidgets('the Back button over the video leaves the channel', (
      tester,
    ) async {
      await _watching(tester, (app, screen) async {
        await screen.tapButton('Back');
        await screen.wait(const Duration(milliseconds: 500));
        _expectHome(screen);
      });
    });

    testWidgets(
      "in full screen the phone's back leaves too, and full screen is "
      'still on next time',
      (tester) async {
        await _watching(
          tester,
          size: phoneLandscape,
          settings: {'fullScreen': true},
          (app, screen) async {
            await screen.goBack();
            _expectHome(screen);
            expect(app.settings.fullScreen, isTrue);
          },
        );
      },
    );

    testWidgets('it closes the emote menu first', (tester) async {
      await _watching(tester, signedIn: true, (app, screen) async {
        await screen.openEmoteMenu();
        await screen.goBack();
        expect(screen.hasEmoteMenu, isFalse);
        expect(screen.video, findsOneWidget);
        await screen.goBack();
        _expectHome(screen);
      });
    });

    testWidgets('it puts the keyboard away first', (tester) async {
      await _watching(tester, signedIn: true, (app, screen) async {
        await screen.openKeyboard();
        await screen.goBack();
        expect(tester.testTextInput.isVisible, isFalse);
        expect(screen.video, findsOneWidget);
        await screen.goBack();
        _expectHome(screen);
      });
    });

    testWidgets('it closes the quality list first', (tester) async {
      await _watching(tester, (app, screen) async {
        await tester.tap(find.byIcon(Icons.settings));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('QUALITY'), findsOneWidget);

        await screen.goBack();
        expect(find.text('QUALITY'), findsNothing);
        expect(screen.video, findsOneWidget);
      });
    });
  });

  group('leaving', () {
    testWidgets('it stops the video and the chat, lets the screen sleep, and '
        'gives back the bars and the rotation', (tester) async {
      await _watching(tester, size: phoneLandscape, (app, screen) async {
        await screen.connectChat();
        expect(app.phone.wakelock.isOn, isTrue);
        expect(screen.system.bars.last, 'hidden');
        app.phone.player.calls.clear();

        await screen.goBack();
        await tester.pumpUntil(
          () => !app.sockets.chat.latest.isOpen,
          waitingFor: 'the chat to hang up',
        );
        expect(
          app.phone.player.calls.map((call) => call.method),
          contains('dispose'),
        );
        expect(app.phone.wakelock.isOn, isFalse);
        expect(screen.system.bars.last, 'shown');
        expect(screen.system.rotations, [isEmpty]);
      });
    });

    for (final (name, settings) in [
      ('native', <String, dynamic>{}),
      ('web', webPlayer),
    ]) {
      testWidgets('the sleep timer stops the $name player on a locked phone', (
        tester,
      ) async {
        await _watching(tester, settings: settings, (app, screen) async {
          final web = app.phone.webViews.all.firstOrNull;
          bool isStopped() =>
              web?.scripts.any((script) => script.endsWith('?.pause();')) ??
              app.phone.player.callsTo('pause').isNotEmpty;

          await screen.tapButton('More');
          await tester.tap(find.text('Sleep timer'));
          await screen.settle();
          await tester.tap(find.text('5 minutes'));
          await screen.settle();
          expect(isStopped(), isFalse);

          // Nothing is drawn from here on.
          for (final state in [
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);
          }
          await tester.pump(const Duration(minutes: 5));
          expect(isStopped(), isTrue);

          for (final state in [
            AppLifecycleState.hidden,
            AppLifecycleState.inactive,
            AppLifecycleState.resumed,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);
          }
          await screen.settle();
          _expectHome(screen);
          expect(app.phone.player.callsTo('play'), isEmpty);
        });
      });
    }

    testWidgets('the sleep timer also stops a channel opened on top of it', (
      tester,
    ) async {
      await _watching(tester, (app, screen) async {
        await screen.tapButton('More');
        await tester.tap(find.text('Sleep timer'));
        await screen.settle();
        await tester.tap(find.text('5 minutes'));
        await screen.settle();

        await screen.openAnother(id: '1002', name: 'Sage');
        screen.report(playing: true);
        await screen.settle();
        app.phone.player.calls.clear();
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.pump(const Duration(minutes: 5));
        expect(app.phone.player.callsTo('pause'), isNotEmpty);

        for (final state in [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await screen.settle();
        _expectHome(screen);
        expect(app.phone.player.callsTo('play'), isEmpty);
      });
    });

    testWidgets('leaving before anything has loaded is fine', (tester) async {
      await _opened(tester, (app, screen) async {
        await screen.goBack();
        _expectHome(screen);
        await tester.pump(const Duration(minutes: 1));
        expect(tester.takeException(), isNull);
        expect(app.phone.player.playing, isNull);
      });
    });
  });

  group('coming back to the app', () {
    testWidgets('a channel that was left stays silent', (tester) async {
      await _watching(tester, (app, screen) async {
        screen.report(playing: false);
        await screen.goBack();
        await tester.pumpUntil(
          () => app.phone.player.callsTo('dispose').isNotEmpty,
          waitingFor: 'the player to go',
        );
        app.phone.player.calls.clear();
        app.http.requests.clear();
        await _leaveAndReturn(tester);
        await screen.settle();
        expect(app.phone.player.calls, isEmpty);
        expect(app.http.requests, isEmpty);
      });
    });

    testWidgets('a video the phone stopped plays again', (tester) async {
      await _watching(tester, (app, screen) async {
        screen.report(playing: false);
        await tester.pump();
        app.phone.player.calls.clear();
        await _leaveAndReturn(tester);
        expect(app.phone.player.callsTo('play'), hasLength(1));
      });
    });

    testWidgets('a video the person paused stays paused', (tester) async {
      await _watching(tester, (app, screen) async {
        await screen.tapButton('Pause');
        screen.report(playing: false);
        await tester.pump();
        app.phone.player.calls.clear();
        await _leaveAndReturn(tester);
        expect(app.phone.player.callsTo('play'), isEmpty);
      });
    });
  });

  group('opening another channel on top', () {
    Future<void> openSage(TestApp app, ChannelScreen screen) async {
      answerChannelInfo(
        app,
        id: '1002',
        login: 'sage',
        stream: streamJson(userId: '1002', name: 'Sage', title: 'Baking bread'),
      );
      await screen.openAnother(id: '1002', name: 'Sage');
      await screen.tester.pumpUntil(
        () => screen.seesText('Baking bread'),
        waitingFor: 'the other channel',
      );
      if (!app.settings.useNativePlayer) return;
      await screen.tester.pump(FakePlayer.startUp);
      app.phone.player.report('isInitialized');
      await screen.tester.pumpUntil(
        () => app.phone.player.playing?.contains('sage') ?? false,
        waitingFor: 'the other video',
      );
    }

    for (final (name, settings) in [
      ('native', <String, dynamic>{}),
      ('web', webPlayer),
    ]) {
      testWidgets('the $name player shows the new one, and back returns to the '
          'first', (tester) async {
        await _watching(tester, settings: settings, (app, screen) async {
          final web = name == 'web';
          await openSage(app, screen);
          final playing = web
              ? '${app.phone.webViews.latest.loaded.single}'
              : app.phone.player.playing;
          expect(playing, contains('sage'));

          app.phone.player.calls.clear();
          await screen.goBack();
          if (web) {
            expect('${app.phone.webViews.latest.loaded.last}', 'about:blank');
            expect(app.phone.webViews.all.first.loaded, hasLength(1));
          } else {
            await tester.pumpUntil(
              () => app.phone.player.callsTo('dispose').isNotEmpty,
              waitingFor: 'the second player to go',
            );
            expect(app.phone.player.callsTo('dispose'), hasLength(1));
            expect(app.phone.player.callsTo('load'), isEmpty);
          }
          expect(screen.seesText('Planting a tree'), isTrue);
          expect(find.text('Baking bread'), findsNothing);
        });
      });

      testWidgets('the first video pauses, and plays again on the way back, in '
          'the $name player', (tester) async {
        await _watching(tester, settings: settings, (app, screen) async {
          final first = app.phone.webViews.all.firstOrNull;
          int told(String action) =>
              first?.scripts
                  .where((script) => script.endsWith('?.$action();'))
                  .length ??
              app.phone.player.callsTo(action).length;

          await openSage(app, screen);
          expect(told('pause'), 1);
          if (first != null) {
            first.post('VideoPause', '');
          } else {
            screen.report(playing: false);
          }
          await tester.pump();
          await _leaveAndReturn(tester);

          final played = told('play');
          await screen.goBack();
          await screen.settle();
          expect(told('play') - played, 1);
        });
      });
    }

    testWidgets(
      'sideways, going back to the first hides the system bars again',
      (tester) async {
        await _watching(tester, size: phoneLandscape, settings: webPlayer, (
          app,
          screen,
        ) async {
          await openSage(app, screen);
          expect(screen.system.bars.last, 'hidden');
          await screen.goBack();
          await screen.settle();
          expect(screen.system.bars.last, 'hidden');
        });
      },
    );

    testWidgets('on Android, the small window follows the first again', (
      tester,
    ) async {
      await _watching(tester, phone: 'android', (app, screen) async {
        await openSage(app, screen);
        await screen.goBack();
        await screen.settle();

        await app.phone.pip.enter();
        await tester.pump();
        expect(tester.getSize(screen.video), phonePortrait);
        expect(screen.chat, findsNothing);
        app.phone.player.calls.clear();
        await app.phone.pip.tap('pause');
        expect(app.phone.player.callsTo('pause'), hasLength(1));
      });
    });

    testWidgets("on Android, the small window's button fits the first again", (
      tester,
    ) async {
      await _watching(tester, phone: 'android', (app, screen) async {
        app.phone.player.report('pause');
        await tester.pump();
        await openSage(app, screen);
        // What the other channel left behind.
        app.phone.pip.calls.clear();
        await screen.goBack();
        await screen.settle();
        final button = app.phone.pip.calls.lastWhere(
          (call) => call.method == 'setIsPlaying',
        );
        expect(button.arguments, {'isPlaying': false});
        expect(
          app.phone.pip.calls.map((call) => call.method).toList(),
          containsAllInOrder(['setPipLayout', 'setIsPlaying']),
        );
      });
    });
  });

  group("Android's small window", () {
    Future<void> becomes(WidgetTester tester, List<AppLifecycleState> states) {
      states.forEach(tester.binding.handleAppLifecycleStateChanged);
      return tester.pump();
    }

    testWidgets('shows only the video, and making it big again plays on', (
      tester,
    ) async {
      await _watching(tester, phone: 'android', (app, screen) async {
        await becomes(tester, [AppLifecycleState.inactive]);
        await app.phone.pip.enter();
        await tester.pump();
        expect(tester.getSize(screen.video), phonePortrait);
        expect(screen.chat, findsNothing);
        expect(screen.overlay, findsNothing);

        app.phone.player.calls.clear();
        await app.phone.pip.exit();
        await becomes(tester, [AppLifecycleState.resumed]);
        expect(screen.chat, findsOneWidget);
        expect(app.phone.player.callsTo('pause'), isEmpty);
      });
    });

    testWidgets('opening it closes the sheets on top of the video', (
      tester,
    ) async {
      await _watching(tester, phone: 'android', (app, screen) async {
        await tester.tap(find.byTooltip('More'));
        await screen.settle();
        await tester.tap(find.text('Chatters'));
        await screen.settle();
        expect(find.byType(BottomSheet), findsWidgets);

        await becomes(tester, [AppLifecycleState.inactive]);
        await app.phone.pip.enter();
        await screen.settle();
        expect(find.byType(BottomSheet), findsNothing);
        expect(tester.getSize(screen.video), phonePortrait);

        await app.phone.pip.exit();
        await becomes(tester, [AppLifecycleState.resumed]);
        expect(screen.chat, findsOneWidget);
      });
    });

    testWidgets('closing it pauses the video', (tester) async {
      await _watching(tester, phone: 'android', (app, screen) async {
        await becomes(tester, [AppLifecycleState.inactive]);
        await app.phone.pip.enter();
        await tester.pump();

        app.phone.player.calls.clear();
        await becomes(tester, [
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]);
        await app.phone.pip.exit();
        await tester.pump();
        expect(app.phone.player.callsTo('pause'), hasLength(1));

        screen.report(playing: false);
        await becomes(tester, [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]);
        expect(app.phone.player.callsTo('play'), isEmpty);
      });
    });

    testWidgets('closing it while the video loads keeps it quiet', (
      tester,
    ) async {
      await _opened(tester, phone: 'android', (app, screen) async {
        await becomes(tester, [AppLifecycleState.inactive]);
        await app.phone.pip.enter();
        await becomes(tester, [
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]);
        await app.phone.pip.exit();
        await tester.pump();

        app.phone.player.calls.clear();
        await screen.play();
        expect(app.phone.player.callsTo('pause'), hasLength(1));
        await becomes(tester, [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]);
      });
    });

    testWidgets('a phone without one is not offered it, nor asked for it', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        app.phone.pip.isAvailable = false;
        final screen = ChannelScreen(tester, app, phone: 'android');
        answerChannelInfo(app, stream: streamJson());
        await screen.open();
        await screen.play();
        await screen.tapVideo();
        expect(find.byTooltip('Refresh'), findsOneWidget);
        expect(find.byTooltip('Enter picture-in-picture'), findsNothing);
        await tester.drag(screen.video, const Offset(0, 200));
        await screen.settle();
        expect(
          app.phone.pip.calls.map((call) => call.method),
          isNot(contains(anyOf('setPipLayout', 'enterPipMode'))),
        );
      });
    });
  });

  testWidgets('sideways, where the chat goes can change while watching', (
    tester,
  ) async {
    await _watching(tester, size: phoneLandscape, (app, screen) async {
      app.settings.landscapeChatLeftSide = true;
      await screen.settle();
      expect(_place(screen, screen.chat, phoneLandscape), 'left');

      app.settings.landscapeForceVerticalChat = true;
      await screen.settle();
      await screen.doubleTapVideo();
      expect(app.settings.fullScreen, isFalse);

      app.settings.landscapeForceVerticalChat = false;
      await screen.settle();
      await screen.doubleTapVideo();
      expect(app.settings.fullScreen, isTrue);
    });
  });

  testWidgets('a sideways phone with chat kept below the video leaves the chat '
      'room', (tester) async {
    await withApp(tester, settings: {'landscapeForceVerticalChat': true}, (
      app,
    ) async {
      final screen = ChannelScreen(tester, app);
      answerChannelInfo(app, stream: streamJson());
      await screen.open(size: phoneLandscape);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(screen.chat).height, closeTo(156, 1));
      expect(tester.getSize(screen.video).height, closeTo(234, 1));
      expect(tester.getCenter(screen.video).dx, phoneLandscape.width / 2);

      await screen.doubleTapVideo();
      expect(app.settings.fullScreen, isFalse);
    });
  });
}

/// Opens a live channel and runs [body] while the video is still loading.
Future<void> _opened(
  WidgetTester tester,
  Future<void> Function(TestApp app, ChannelScreen screen) body, {
  Size size = phonePortrait,
  Map<String, dynamic>? settings,
  bool signedIn = false,
  String? phone,
}) => withApp(tester, settings: settings ?? const {}, (app) async {
  final screen = ChannelScreen(tester, app, phone: phone);
  if (signedIn) await app.signIn();
  answerChannelInfo(app, stream: streamJson());
  await screen.open(size: size);
  await body(app, screen);
});

/// Opens a live channel and runs [body] once the video plays, or at once when
/// the video is off.
Future<void> _watching(
  WidgetTester tester,
  Future<void> Function(TestApp app, ChannelScreen screen) body, {
  Size size = phonePortrait,
  Map<String, dynamic>? settings,
  bool signedIn = false,
  String? phone,
}) => _opened(
  tester,
  size: size,
  settings: settings,
  signedIn: signedIn,
  phone: phone,
  (app, screen) async {
    if (app.settings.showVideo) await screen.play();
    await body(app, screen);
  },
);

/// Changes what the video does while a finger is on it.
Future<void> _change(
  TestApp app,
  ChannelScreen screen, {
  required String to,
}) async {
  switch (to) {
    case 'loads and plays':
      await screen.play();
    case 'comes back from picture-in-picture':
      app.phone.player.reportPip(started: false);
    default:
      screen.report(playing: to == 'plays');
  }
}

/// Moves [finger] down at [speed], in points per second, and lifts it.
Future<void> _letGoAt(TestGesture finger, double speed) async {
  const step = Duration(milliseconds: 10);
  var now = const Duration(seconds: 1);
  for (var i = 0; i < 6; i++) {
    now += step;
    await finger.moveBy(Offset(0, speed / 100), timeStamp: now);
  }
  await finger.up(timeStamp: now);
}

/// Leaves the app for another one, and comes back.
Future<void> _leaveAndReturn(WidgetTester tester) async {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await tester.pump();
}

void _expectLineAtChatEdge(ChannelScreen screen) {
  final chat = screen.tester.getRect(screen.chat);
  final edge = screen.app.settings.landscapeChatLeftSide
      ? chat.right
      : chat.left;
  expect(screen.tester.getCenter(screen.divider).dx, closeTo(edge, 0.5));
}

void _expectHome(ChannelScreen screen) {
  expect(screen.video, findsNothing);
  expect(screen.seesText('Home'), isTrue);
}

/// Where [what] is, in words.
String _place(ChannelScreen screen, Finder what, Size size) {
  if (!screen.isSeen(what)) return 'hidden';
  final box = screen.tester.getRect(what);
  if (box == Offset.zero & size) return 'whole screen';

  final isWide = box.width == size.width;
  if (isWide && box.top == 0) return 'top';
  if (isWide && !screen.isSeen(screen.video)) return 'below the title';

  final video = screen.tester.getRect(screen.video);
  if (isWide) {
    return box.top >= video.bottom ? 'below the video' : 'covering the video';
  }
  final side = box.left == 0
      ? 'left'
      : box.right == size.width
      ? 'right'
      : 'middle';
  final overVideo = box != video && video.overlaps(box);
  return overVideo ? 'over the $side of the video' : side;
}

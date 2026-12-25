import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/settings/settings.dart';
import 'package:material_ui/material_ui.dart';

import '../chat_screen.dart';

const _colorUrl = 'https://api.twitch.tv/helix/chat/color';

Future<void> _openMenu(ChatScreen screen) => screen.tap(find.byTooltip('More'));

/// Opens the color list with Twitch saying that the current one is [current].
Future<void> _openColors(ChatScreen screen, {required String current}) async {
  screen.app.http.mock.onGet(
    _colorUrl,
    (server) => server.reply(
      200,
      reply([
        {'user_id': '9001', 'color': current},
      ]),
    ),
  );
  await _openMenu(screen);
  await screen.tap(find.text('Username color'));
}

FilledButton _save(WidgetTester tester) =>
    tester.widget(find.widgetWithText(FilledButton, 'Save'));

/// The color with the tick.
String? _chosenColor() {
  final ticked = find.ancestor(
    of: find.byIcon(Icons.check),
    matching: find.byType(ListTile),
  );
  return ticked.evaluate().isEmpty ? null : linesIn(ticked).single;
}

void main() {
  testWidgets('the menu has these entries', (tester) async {
    await withChat(tester, (screen) async {
      await _openMenu(screen);
      expect(linesIn(find.byType(BottomSheet)), [
        'Chat only',
        'Refresh emotes and badges',
        'Reconnect',
        'Username color',
        'Chatters',
        'Add chat',
        'Sleep timer',
        'Settings',
      ]);
    });
  });

  testWidgets('signed out, there is no name to color', (tester) async {
    await withChat(tester, signedIn: false, (screen) async {
      await _openMenu(screen);
      expect(find.text('Username color'), findsNothing);
      expect(find.text('Reconnect'), findsOneWidget);
    });
  });

  testWidgets('the video can be left out and brought back', (tester) async {
    await withChat(tester, (screen) async {
      await _openMenu(screen);
      await screen.tap(find.text('Chat only'));
      expect(screen.app.settings.showVideo, isFalse);
      expect(find.text('Reconnect'), findsNothing, reason: 'the menu closes');

      await _openMenu(screen);
      await screen.tap(find.text('Show video'));
      expect(screen.app.settings.showVideo, isTrue);
    });
  });

  testWidgets('reconnecting joins the chat again', (tester) async {
    await withChat(tester, (screen) async {
      await _openMenu(screen);
      await screen.tap(find.text('Reconnect'));
      expect(screen.notification, 'Reconnecting to chat...');
      expect(find.text('Reconnect'), findsNothing);
      await tester.pumpUntil(
        () => !screen.server.isOpen,
        waitingFor: 'the app to leave',
      );
      screen.server = await screen.joined('mapletree');
      await screen.receive([chatLine('Good morning')]);
      expect(screen.messages.last, ['Rowan: Good morning']);
    });
  });

  testWidgets('refreshing asks for the emotes again and says when it is done', (
    tester,
  ) async {
    await withChat(
      tester,
      answers: (app) => answerEmotes(app, {
        'BTTV channel': ['treeWave'],
      }),
      (screen) async {
        const url = 'https://api.betterttv.net/3/cached/users/twitch/2002';
        await screen.receive([chatLine('oakDance')]);
        screen.app.http.mock.onGet(
          url,
          (server) => server.reply(200, {
            'channelEmotes': [
              {'id': 'oakDance', 'code': 'oakDance'},
            ],
            'sharedEmotes': <Json>[],
          }, delay: const Duration(seconds: 3)),
        );
        final before = screen.app.http.requestsTo(url).length;

        await _openMenu(screen);
        await screen.tap(find.text('Refresh emotes and badges'));
        expect(screen.app.http.requestsTo(url), hasLength(before + 1));
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        await screen.tap(find.text('Refresh emotes and badges'));
        expect(
          screen.app.http.requestsTo(url),
          hasLength(before + 1),
          reason: 'it is already busy',
        );

        await tester.pump(const Duration(seconds: 1));
        await screen.settle();
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.byIcon(Icons.check_rounded), findsOneWidget);
        expect(screen.app.phone.system.haptics, contains('lightImpact'));
        await tester.pump(const Duration(seconds: 2));
        await screen.settle();
        expect(find.byIcon(Icons.check_rounded), findsNothing);

        await screen.tapAway();
        await screen.receive([chatLine('oakDance', id: 'message-2')]);
        expect(screen.messages.last, ['Rowan: [oakDance]']);
      },
    );
  });

  testWidgets('settings open from the menu', (tester) async {
    await withChat(tester, (screen) async {
      await _openMenu(screen);
      await screen.tap(find.text('Settings'));
      expect(find.byType(Settings), findsOneWidget);
    });
  });

  group('name color', () {
    testWidgets('the current color is ticked, and another can be saved', (
      tester,
    ) async {
      await withChat(tester, (screen) async {
        screen.app.http.mock.onPut(
          _colorUrl,
          (server) => server.reply(204, null),
        );
        await screen.receive([userState()]);
        await _openColors(screen, current: '#8a2be2');
        expect(screen.asked(_colorUrl), ['GET user_id=9001']);
        expect(_chosenColor(), 'Blue Violet');
        expect(
          find.textContaining('How it will look in chat', findRichText: true),
          findsOneWidget,
        );

        await screen.tap(find.text('Coral'));
        expect(_chosenColor(), 'Coral');
        await screen.tap(find.text('Save'));
        expect(screen.asked(_colorUrl).last, 'PUT user_id=9001&color=coral');
        expect(find.text('Save'), findsNothing);
        expect(
          find.text('Chat color updated successfully!').hitTestable(),
          findsOneWidget,
        );
      });
    });

    testWidgets('a color that could not be saved says so', (tester) async {
      await withChat(tester, (screen) async {
        screen.app.http.mock.onPut(
          _colorUrl,
          (server) => server.reply(500, null),
        );
        await screen.receive([userState()]);
        await _openColors(screen, current: '#8a2be2');
        await screen.tap(find.text('Coral'));
        await screen.tap(find.text('Save'));
        expect(
          find
              .text('Failed to update chat color. Please try again.')
              .hitTestable(),
          findsOneWidget,
        );
      });
    });

    testWidgets('a color outside the list ticks nothing', (tester) async {
      await withChat(tester, (screen) async {
        await _openColors(screen, current: '#123456');
        expect(_chosenColor(), isNull);
        expect(_save(tester).onPressed, isNull);
        expect(
          find.textContaining('How it will look in chat', findRichText: true),
          findsNothing,
        );
        await screen.tap(find.text('Blue'));
        expect(_save(tester).onPressed, isNotNull);
      });
    });

    testWidgets('cancelling saves nothing', (tester) async {
      await withChat(tester, (screen) async {
        await _openColors(screen, current: '');
        await screen.tap(find.text('Blue'));
        await screen.tap(find.text('Cancel'));
        expect(find.text('Save'), findsNothing);
        expect(screen.asked(_colorUrl), ['GET user_id=9001']);
      });
    });

    testWidgets('a color Twitch refuses says so', (tester) async {
      await withChat(tester, (screen) async {
        screen.app.http.mock.onPut(
          _colorUrl,
          (server) => server.reply(400, null),
        );
        await _openColors(screen, current: '');
        await screen.tap(find.text('Blue'));
        await screen.tap(find.text('Save'));
        expect(
          find.text('Failed to update chat color. Please try again.'),
          findsOneWidget,
        );
      });
    });
  });

  group('sleep timer', () {
    /// The entry in the menu, which counts down.
    Finder entry() => find.ancestor(
      of: find.byIcon(Icons.timer_rounded),
      matching: find.byType(ListTile),
    );

    /// Opens the list from the menu and sets a timer of some [minutes], as
    /// long as it takes to touch the screen.
    Future<void> setTimer(ChatScreen screen, int minutes) async {
      await screen.tap(entry());
      await screen.tester.tap(
        find.text(
          minutes < 60
              ? '$minutes minutes'
              : '${minutes ~/ 60} hour${minutes == 60 ? '' : 's'}',
        ),
      );
      await screen.tester.pump();
    }

    testWidgets('it can be set to one of these', (tester) async {
      // Tall enough that the whole list is on screen.
      await withChat(tester, size: const Size(390, 2400), (screen) async {
        await _openMenu(screen);
        await screen.tap(entry());
        expect(linesIn(find.byType(BottomSheet).last), [
          'SLEEP TIMER',
          for (final minutes in [5, 10, 15, 30]) '$minutes minutes',
          '1 hour',
          for (var hours = 2; hours <= 12; hours++) '$hours hours',
        ]);
      });
    });

    runWidgetCases('chat-screen/sleep_timer', (tester, c) async {
      await withChat(tester, (screen) async {
        await _openMenu(screen);
        await setTimer(screen, c.given['minutes']);
        await tester.pump(Duration(seconds: c.when.single['after']));
        await screen.settle();
        final gone = entry().evaluate().isEmpty;
        expect({
          'shown': gone ? null : linesIn(entry()).single,
          'leaves': gone,
        }, c.then);
      });
    });

    testWidgets('when time is up the app goes back to its first page', (
      tester,
    ) async {
      await withChat(tester, (screen) async {
        await _openMenu(screen);
        await setTimer(screen, 5);
        await screen.settle();
        await screen.tap(find.text('Settings'));
        await tester.pump(const Duration(seconds: 298));
        await screen.settle();
        expect(find.byType(Settings), findsOneWidget);
        // Known bug, pinned as is: it takes one second longer than the time
        // that was set.
        await tester.pump(const Duration(seconds: 1));
        await screen.settle();
        expect(find.byType(Settings), findsNothing);
        expect(find.text('Sleep timer'), findsNothing);
        expect(screen.input, findsOneWidget);
      });
    });

    testWidgets('it goes on when the chat it was set in closes, and shows in '
        'the others', (tester) async {
      await withChat(tester, (screen) async {
        await screen.addChat();
        await _openMenu(screen);
        await setTimer(screen, 5);
        await screen.settle();
        await screen.tapAway();

        screen.tabs.removeTab(1);
        await screen.settle();
        await _openMenu(screen);
        expect(linesIn(entry()).single, startsWith('4m 5'));

        await screen.tap(find.text('Settings'));
        await tester.pump(const Duration(minutes: 5));
        await screen.settle();
        expect(find.byType(Settings), findsNothing);
      });
    });

    testWidgets('a timer can be called off', (tester) async {
      await withChat(tester, (screen) async {
        await _openMenu(screen);
        await screen.tap(entry());
        expect(find.textContaining('Cancel'), findsNothing);
        await screen.tapAway();
        await setTimer(screen, 5);
        await tester.pump(const Duration(seconds: 60));
        await screen.settle();

        await screen.tap(entry());
        expect(find.textContaining('Cancel   3m 5'), findsOneWidget);
        await screen.tap(find.textContaining('Cancel'));
        expect(linesIn(entry()), ['Sleep timer']);
        await tester.pump(const Duration(minutes: 10));
        expect(find.text('Reconnect'), findsOneWidget);
      });
    });

    testWidgets('a new time takes the place of the old one', (tester) async {
      await withChat(tester, (screen) async {
        await _openMenu(screen);
        await setTimer(screen, 5);
        await tester.pump(const Duration(seconds: 200));
        await screen.settle();
        await setTimer(screen, 10);
        expect(linesIn(entry()), ['10m 0s']);
        await tester.pump(const Duration(seconds: 200));
        expect(linesIn(entry()), ['6m 40s']);
      });
    });
  });
}

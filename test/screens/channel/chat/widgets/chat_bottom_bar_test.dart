import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/widgets/chat_input/chat_text_field.dart';
import 'package:material_ui/material_ui.dart';

import '../chat_screen.dart';

/// Opens a second chat, so that chats can be merged, and comes back.
Future<void> _mergeWithFern(ChatScreen screen) async {
  screen.tabs.addTab(
    channelId: '1002',
    channelLogin: 'fern',
    displayName: 'Fern',
  );
  await screen.joined('fern');
  await screen.tap(find.widgetWithText(InputChip, 'MapleTree'));
  await screen.tap(find.byTooltip('Chat options'));
  await screen.tap(find.text('Merge chats'));
  await screen.tapAway();
}

/// The gray text in the empty field.
String _hint(WidgetTester tester) =>
    tester.widget<ChatTextField>(find.byType(ChatTextField).first).hintText;

Future<bool> _canWrite(ChatScreen screen) async {
  await screen.tester.tap(
    find.byType(ChatTextField).first,
    warnIfMissed: false,
  );
  await screen.settle();
  return screen.isTyping;
}

void main() {
  runWidgetCases('chat-screen/input', (tester, c) async {
    final given = c.given as Json;
    final connection = given['connection'];
    final settings = {...?given['settings'] as Json?};
    // Set last, or the delay would hold the other lines back too.
    final delay = settings.remove('chatDelay') as double?;
    await withChat(
      tester,
      settings: settings,
      signedIn: given['signedIn'] != false,
      join: connection != 'connecting',
      (screen) async {
        if (given['merged'] == true) await _mergeWithFern(screen);
        if (given['room'] case final String room) await screen.receive([room]);
        if (given['replying'] == true) {
          await screen.receive([chatLine('Good morning')]);
          await screen.longPress(screen.message('Good morning'));
          await screen.tap(find.text('Reply to message'));
        }
        if (given['sending'] == true) {
          await screen.type('hello');
          await tester.testTextInput.receiveAction(TextInputAction.send);
          await screen.settle();
        }
        if (connection == 'lost') {
          screen.server.drop();
          await tester.pumpUntil(
            () => !screen.chat.isConnected,
            waitingFor: 'the app to notice',
          );
          await screen.settle();
        }

        if (delay != null) screen.app.settings.chatDelay = delay;
        await screen.settle();

        expect(find.text(c.then['says']), findsWidgets);
        expect({
          'says': _hint(tester),
          'canWrite': await _canWrite(screen),
        }, c.then);
      },
    );
  });

  testWidgets('signed out, tapping the field says to log in', (tester) async {
    await withChat(tester, signedIn: false, (screen) async {
      expect(await _canWrite(screen), isFalse);
      expect(screen.notification, 'Log in to chat');
    });
  });

  testWidgets('a message is sent, then shown once Twitch has it', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await screen.receive([userState()]);
      expect(find.byTooltip('Send'), findsNothing);
      await screen.type('Good morning');
      expect(find.byTooltip('More'), findsNothing);
      await screen.tap(find.byTooltip('Send'));
      await tester.pumpUntilCaughtUp(screen.server);

      expect(
        screen.server.received,
        contains('PRIVMSG #mapletree :Good morning'),
      );
      expect(find.byTooltip('Sending...'), findsOneWidget);
      expect(screen.typed, 'Good morning');
      expect(screen.messages.last, isNot(contains('Willow: Good morning')));

      await screen.tap(find.byTooltip('Sending...'));
      await screen.receive([userState(id: 'message-9')]);
      expect(screen.messages.last, ['Willow: Good morning']);
      expect(screen.typed, isEmpty);
      expect(find.byTooltip('More'), findsOneWidget);
      expect(
        screen.server.received.where((line) => line.startsWith('PRIVMSG')),
        hasLength(1),
      );
    });
  });

  runWidgetCases('chat-screen/refusals', (tester, c) async {
    await withChat(tester, (screen) async {
      await screen.receive([userState()]);
      await screen.type(c.given['typed']);
      await screen.tap(find.byTooltip('Send'));
      await screen.receive([for (final step in c.when) step['server']]);
      expect({
        'typed': screen.typed,
        'says': screen.notification,
        'canWrite': await _canWrite(screen),
      }, c.then);
      expect(
        screen.messages.where(
          (lines) => lines.contains('Willow: Good morning'),
        ),
        isEmpty,
      );
    });
  });

  testWidgets('a reply says whom it answers and is sent as one', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await screen.receive([userState(), chatLine('How are you?')]);
      await screen.longPress(screen.message('How are you?'));
      await screen.tap(find.text('Reply to message'));
      // Known bug, pinned as is: closing the menu takes the focus back from the
      // text field, so the keyboard stays away. It should open.
      expect(screen.isTyping, isFalse);
      expect(find.byTooltip('Cancel reply'), findsOneWidget);
      expect(find.byTooltip('How are you?'), findsOneWidget);

      await screen.type('fine, thanks');
      await screen.tap(find.byTooltip('Send'));
      await tester.pumpUntilCaughtUp(screen.server);
      expect(
        screen.server.received,
        contains(
          '@reply-parent-msg-id=message-1 PRIVMSG #mapletree :fine, thanks',
        ),
      );
      await screen.receive([userState(id: 'message-9')]);
      expect(screen.messages.last, [
        'Rowan: How are you?',
        'Willow: fine, thanks',
      ]);
      expect(find.byTooltip('Cancel reply'), findsNothing);
    });
  });

  testWidgets('a /me reply is shown without its first word', (tester) async {
    await withChat(tester, (screen) async {
      await screen.receive([userState(), chatLine('How are you?')]);
      await screen.longPress(screen.message('How are you?'));
      await screen.tap(find.text('Reply to message'));
      await screen.type('/me waves back');
      await screen.tap(find.byTooltip('Send'));
      await screen.receive([userState(id: 'message-9')]);
      // Known bug, pinned as is: a reply starts with the name it answers, and
      // that word is always hidden, but a /me reply is kept without the name.
      // It should read "Willow waves back".
      expect(screen.messages.last, ['Rowan: How are you?', 'Willow back']);
    });
  });

  testWidgets('a reply can be called off without losing the text', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await screen.receive([chatLine('How are you?')]);
      await screen.longPress(screen.message('How are you?'));
      await screen.tap(find.text('Reply to message'));
      await screen.type('fine, thanks');
      await screen.tap(find.byTooltip('Cancel reply'));
      expect(find.byTooltip('Cancel reply'), findsNothing);
      expect(screen.typed, 'fine, thanks');
      expect(screen.isTyping, isTrue);

      await screen.tap(find.byTooltip('Send'));
      await tester.pumpUntilCaughtUp(screen.server);
      expect(
        screen.server.received,
        contains('PRIVMSG #mapletree :fine, thanks'),
      );
    });
  });

  runWidgetCases('chat-screen/finishing', (tester, c) async {
    await withChat(
      tester,
      settings: c.given['settings'] ?? const {},
      answers: (app) => answerEmotes(app, {
        'BTTV channel': ['treeWave', 'TreeHug', 'oakDance'],
        'FFZ channel': ['pineNod'],
      }),
      (screen) async {
        await screen.receive([
          for (final name in ['Rowan', 'Rowena', 'Fern'])
            chatLine('hi', from: name, id: name),
        ]);
        await screen.type(c.given['typed']);
        if (c.given['cursor'] case final int offset) {
          screen.chat.textController.selection = TextSelection.collapsed(
            offset: offset,
          );
          await screen.settle();
        }
        for (final step in c.when) {
          final String choice = step['tap'];
          if (findPicture(choice).evaluate().isNotEmpty) {
            await screen.tapPicture(choice);
          } else {
            await screen.tap(find.widgetWithText(TextButton, choice));
          }
          expect(screen.isTyping, isTrue, reason: 'the keyboard stays');
          expect(
            screen.chat.textController.selection,
            TextSelection.collapsed(offset: screen.typed.length),
          );
        }

        expect({
          'emotes': [
            for (final name in ['treeWave', 'TreeHug', 'oakDance', 'pineNod'])
              if (find
                  .ancestor(
                    of: findPicture(name),
                    matching: find.byType(ListView),
                  )
                  .evaluate()
                  .isNotEmpty)
                name,
          ],
          'names': [
            for (final name in ['fern', 'rowan', 'rowena'])
              if (find.widgetWithText(TextButton, name).evaluate().isNotEmpty)
                name,
          ],
          'typed': screen.typed,
        }, c.then);
      },
    );
  });

  testWidgets('holding an offered emote says what it is', (tester) async {
    await withChat(
      tester,
      answers: (app) => answerEmotes(app, {
        'BTTV channel': ['treeWave'],
      }),
      (screen) async {
        await screen.type('tree');
        await tester.longPress(findPicture('treeWave'), warnIfMissed: false);
        await screen.settle();
        expect(find.text('BetterTTV channel emote'), findsOneWidget);
        expect(screen.typed, 'tree');
      },
    );
  });

  group('sideways in a narrow chat', () {
    testWidgets('a button opens the text field', (tester) async {
      await withChat(tester, size: phoneLandscape, (screen) async {
        expect(find.byType(ChatTextField), findsNothing);
        await screen.tap(find.byTooltip('Enter a message'));
        expect(find.byType(ChatTextField), findsOneWidget);
        expect(screen.isTyping, isTrue);

        await screen.type('hello');
        expect(find.byTooltip('Send'), findsOneWidget);
        await screen.tap(screen.messageFinders.last);
        expect(find.byType(ChatTextField), findsNothing);
        expect(
          find.byTooltip('More'),
          findsOneWidget,
          reason: 'there is no room for both, even with text left over',
        );
      });
    });

    testWidgets('signed out, the button says to log in', (tester) async {
      await withChat(tester, signedIn: false, size: phoneLandscape, (
        screen,
      ) async {
        await tester.tap(
          find.byTooltip('Enter a message'),
          warnIfMissed: false,
        );
        await screen.settle();
        expect(find.byType(ChatTextField), findsNothing);
        expect(screen.notification, 'Log in to chat');
      });
    });

    for (final (why, settings) in [
      ('in a wider chat', {'chatWidth': 0.3}),
      ('without the video', {'showVideo': false}),
    ]) {
      testWidgets('$why the text field is there at once', (tester) async {
        await withChat(tester, settings: settings, size: phoneLandscape, (
          screen,
        ) async {
          expect(find.byType(ChatTextField), findsOneWidget);
          expect(find.byTooltip('Enter a message'), findsNothing);
        });
      });
    }
  });
}

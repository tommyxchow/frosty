import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_bottom_bar.dart';
import 'package:frosty/widgets/chat_input/chat_text_field.dart';
import 'package:frosty/widgets/frosty_cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../chat_screen.dart';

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
        if (given['merged'] == true) {
          await screen.addChat();
          await screen.tap(find.widgetWithText(InputChip, 'MapleTree'));
          await screen.toggleOption('Merge chats');
        }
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

        expect(find.text(c.then['placeholder']), findsWidgets);
        expect({
          'placeholder': _hint(tester),
          'typed': screen.typed,
          'canWrite': await _canWrite(screen),
        }, c.then);
      },
    );
  });

  testWidgets('a screen reader can say what the emote button does', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      final button = find.ancestor(
        of: find.byIcon(Icons.emoji_emotions_outlined),
        matching: find.byType(IconButton),
      );
      expect(tester.getSemantics(button).tooltip, 'Emote menu');
    });
  });

  testWidgets('a screen reader can say the name of each emote it can tap', (
    tester,
  ) async {
    await withChat(
      tester,
      answers: (app) {
        answerEmotes(app, {
          'BTTV channel': ['treeWave', 'TreeHug'],
          '7TV channel': [
            'oakDance',
            {'name': 'rain', 'overlay': true},
          ],
        });
        answerBadges(app, {
          'Twitch': {'moderator/1': 'Moderator'},
        });
      },
      (screen) async {
        void expectNamed(Finder place, List<String> names) {
          final pictures = find.descendant(
            of: place,
            matching: find.byType(FrostyCachedNetworkImage),
          );
          final tappable = {
            for (final picture in pictures.evaluate())
              picture.findAncestorWidgetOfExactType<InkWell>()!,
          };
          expect([
            for (final it in tappable)
              tester.getSemantics(find.byWidget(it)).label,
          ], names);
        }

        await screen.receive([
          chatLine('oakDance rain hi TreeHug', tags: {'badges': 'moderator/1'}),
        ]);
        expectNamed(screen.message('hi'), [
          'Moderator',
          'oakDance with rain',
          'TreeHug',
        ]);

        await screen.type('hi tree');
        expectNamed(find.byType(ChatBottomBar), ['treeWave', 'TreeHug']);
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
      expect(screen.notification, isNull);
      await screen.receive([userState(id: 'message-9')]);
      expect(screen.messages.last, ['Willow: Good morning']);
      expect(screen.typed, isEmpty);
      expect(find.byTooltip('More'), findsOneWidget);
      expect(
        screen.server.received.where((line) => line.startsWith('PRIVMSG')),
        hasLength(1),
      );

      await screen.longPress(screen.messageFinders.last);
      await screen.tap(find.text('Copy message'));
      expect(screen.app.phone.system.clipboard, 'Good morning');
    });
  });

  testWidgets('nothing can be sent until a lost connection is back', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      List<String> sent() => [
        for (final line in screen.app.sockets.chat.received)
          if (line.startsWith('PRIVMSG')) line,
      ];
      await screen.receive([userState()]);
      await screen.type('Good morning');
      screen.server.drop();
      await tester.pumpUntil(
        () => !screen.chat.isConnected,
        waitingFor: 'the app to notice',
      );
      await screen.settle();
      await screen.tap(find.byTooltip('Send'));

      screen.server = await screen.joined('mapletree');
      await screen.settle();
      expect(sent(), isEmpty);
      expect(screen.typed, 'Good morning');
      await screen.tap(find.byTooltip('Send'));
      await tester.pumpUntilCaughtUp(screen.server);
      expect(sent(), ['PRIVMSG #mapletree :Good morning']);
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

  testWidgets('replying to a message opens the keyboard', (tester) async {
    await withChat(tester, (screen) async {
      await screen.receive([chatLine('How are you?')]);
      await screen.longPress(screen.message('How are you?'));
      await screen.tap(find.text('Reply to message'));
      expect(find.byTooltip('Cancel reply'), findsOneWidget);
      expect(screen.isTyping, isTrue);
    });
  });

  testWidgets('a /me reply is shown whole', (tester) async {
    await withChat(tester, (screen) async {
      await screen.receive([userState(), chatLine('How are you?')]);
      await screen.longPress(screen.message('How are you?'));
      await screen.tap(find.text('Reply to message'));
      await screen.type('/me waves back');
      await screen.tap(find.byTooltip('Send'));
      await screen.receive([userState(id: 'message-9')]);
      expect(screen.messages.last, [
        'Rowan: How are you?',
        'Willow waves back',
      ]);
    });
  });

  for (final shown in [true, false]) {
    testWidgets(
      'with Twitch emotes ${shown ? 'on, one is a picture' : 'off, one is text'} while replying and typing',
      (tester) async {
        await withChat(tester, settings: {'showTwitchEmotes': shown}, (
          screen,
        ) async {
          answerEmoteSets(screen.app.http, {
            'own': [
              {'name': 'mapleHi', 'type': 'globals', 'owner': '0'},
            ],
          });
          await screen.receive([
            globalUserState(['own']),
            chatLine('hi leafHug', tags: {'emotes': 'leafHug:3-9'}),
          ]);
          await screen.longPress(screen.message('hi'));
          await screen.tap(find.text('Reply to message'));
          await screen.type('mapleHi there');
          expect(picturesIn(find.byType(ChatBottomBar)), [
            if (shown) ...['leafHug', 'mapleHi'],
          ]);
        });
      },
    );
  }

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
        '7TV channel': ['mapleSpin'],
      }),
      (screen) async {
        answerEmoteSets(screen.app.http, {
          'own': [
            {'name': 'mapleHi', 'type': 'globals', 'owner': '0'},
          ],
        });
        await screen.receive([
          globalUserState(['own']),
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
            TextSelection.collapsed(
              offset: screen.typed.indexOf('$choice ') + choice.length + 1,
            ),
            reason: 'typing goes on behind the choice',
          );
        }

        final offered = find.descendant(
          of: find.byType(ChatBottomBar),
          matching: find.byType(ListView),
        );
        expect({
          'emotes': picturesIn(offered),
          'names': [
            for (final list in offered.evaluate())
              ...linesIn(find.byWidget(list.widget)),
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
          await screen.type('hello');
          expect(find.byTooltip('Send'), findsOneWidget);
        });
      });
    }

    testWidgets('a wider chat has a button to send', (tester) async {
      await withChat(
        tester,
        settings: {'chatWidth': 0.3},
        size: phoneLandscape,
        (screen) async {
          await screen.type('hello');
          expect(find.byTooltip('Send'), findsOneWidget);
        },
      );
    });
  });

  group('a long message', () {
    Finder counter(String text) => find.descendant(
      of: find.byType(ChatTextField),
      matching: find.text(text),
    );

    testWidgets('is counted from 450 characters, and typing stops at 500', (
      tester,
    ) async {
      await withChat(tester, (screen) async {
        await screen.type('a' * 449);
        expect(find.textContaining('/500'), findsNothing);
        await screen.type('a' * 450);
        expect(counter('450/500'), findsOneWidget);

        await screen.type('${'a' * 500}bcd');
        expect(counter('500/500'), findsOneWidget);
        expect(screen.typed, 'a' * 500);

        screen.server.received.clear();
        await screen.tap(find.byTooltip('Send'));
        await tester.pumpUntilCaughtUp(screen.server);
        expect(
          screen.server.received,
          contains('PRIVMSG #mapletree :${'a' * 500}'),
        );
      });
    });

    testWidgets('that an emote made too long stays in the field', (
      tester,
    ) async {
      await withChat(tester, (screen) async {
        screen.server.received.clear();
        final text = '${'a' * 498} tree ';
        screen.chat.textController.text = text;
        await screen.settle();
        expect(counter('504/500'), findsOneWidget);

        await screen.tap(find.byTooltip('Send'));
        await tester.pump(const Duration(seconds: 1));
        expect(screen.server.received, isEmpty);
        expect(screen.typed, text);
        expect(screen.notification, 'Messages can have up to 500 characters');
      });
    });

    testWidgets('counts an emoji the way sending does', (tester) async {
      await withChat(tester, (screen) async {
        // One emoji to look at, and two characters.
        await screen.type('👍🏽' * 300);
        expect(screen.typed, '👍🏽' * 250);
        expect(counter('500/500'), findsOneWidget);
        await screen.type('${'👍🏽' * 250}a');
        expect(screen.typed, '👍🏽' * 250);
      });
    });

    testWidgets('that is almost full keeps what comes after the cursor', (
      tester,
    ) async {
      await withChat(tester, (screen) async {
        final start = 'a' * 490;
        await screen.type('$start the end');
        Future<void> insert(String text) async {
          tester.testTextInput.updateEditingValue(
            TextEditingValue(
              text: '$start$text the end',
              selection: TextSelection.collapsed(offset: 490 + text.length),
            ),
          );
          await screen.settle();
        }

        // Two characters are free, and the family needs seven.
        await insert('👨‍👩‍👧‍👦');
        expect(screen.typed, '$start the end');
        await insert('bcd');
        expect(screen.typed, '${start}bc the end');
        expect(screen.chat.textController.selection.end, 492);
      });
    });

    testWidgets('that is over 500 keeps its end while it is shortened', (
      tester,
    ) async {
      await withChat(tester, (screen) async {
        final text = '${'a' * 498} not the end';
        screen.chat.textController.text = text;
        await screen.settle();

        await screen.type(text.substring(1));
        expect(screen.typed, text.substring(1));
        await screen.type('${text.substring(1)}b');
        expect(screen.typed, text.substring(1));
      });
    });
  });
}

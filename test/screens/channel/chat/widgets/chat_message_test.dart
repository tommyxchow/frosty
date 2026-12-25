import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_user_modal.dart';
import 'package:material_ui/material_ui.dart';

import '../chat_screen.dart';

void main() {
  runWidgetCases('chat-screen/message_taps', (tester, c) async {
    await withChat(tester, settings: c.given['settings'] ?? const {}, (
      screen,
    ) async {
      await screen.receive([chatLine(c.given['text'])]);
      final before = screen.app.http.requests.length;
      await screen.tapText(c.given['tapped']);

      final opened = screen.app.phone.links.opened.singleOrNull;
      final lookedUp = screen.app.http.requests.skip(before).firstOrNull?.uri;
      expect({
        'opens': opened?.url,
        if (opened != null) 'in': opened.inApp ? 'app' : 'browser',
        'looksUp': ?lookedUp?.queryParameters['login'],
        // Looking up somebody who is not there has its own test.
        if (lookedUp == null) 'says': ?screen.notification,
      }, c.then);
    });
  });

  testWidgets('tapping a name with @ that nobody has says so', (tester) async {
    await withChat(tester, (screen) async {
      screen.doesNotKnow('nobody');
      await screen.receive([chatLine('hi @nobody')]);
      await screen.tapText('@nobody');
      expect(find.byTooltip('More'), findsOneWidget);
      expect(screen.notification, 'There\'s no one named "nobody"');
    });
  });

  testWidgets('a name with @ that cannot be looked up says so', (tester) async {
    await withChat(tester, (screen) async {
      screen.app.http.mock.onGet(
        usersUrl,
        queryParameters: {'login': 'fern'},
        (server) => server.reply(500, null),
      );
      await screen.receive([chatLine('hi @fern')]);
      await screen.tapText('@fern');
      expect(screen.notification, 'Couldn\'t look up "fern"');
    });
  });

  testWidgets('a name with @ in an announcement or a sub message can be '
      'tapped', (tester) async {
    await withChat(tester, (screen) async {
      screen.knows(userJson(id: '1002', name: 'Fern'));
      for (final kind in ['announcement', 'resub']) {
        await screen.receive([
          '@display-name=Rowan;id=$kind;login=rowan;msg-id=$kind;'
              'user-id=1001 :tmi.twitch.tv USERNOTICE #mapletree '
              ':hi @fern from the $kind',
        ]);
        await screen.tapText('@fern', within: screen.message('from the $kind'));
        expect(find.byType(ChatUserModal), findsOneWidget, reason: kind);
        await screen.tapAway();
      }
    });
  });

  testWidgets('tapping an emote or a badge says what it is', (tester) async {
    await withChat(
      tester,
      answers: (app) {
        answerEmotes(app, {
          '7TV channel': [
            {'name': 'treeWave', 'realName': 'TreeWave2'},
          ],
        });
        answerBadges(app, {
          'Twitch': {'moderator/1': 'Moderator'},
        });
      },
      (screen) async {
        final phone = screen.app.phone;
        await screen.receive([
          chatLine('treeWave', tags: {'badges': 'moderator/1'}),
        ]);

        await screen.tapPicture('treeWave');
        expect(find.text('treeWave (TreeWave2)'), findsOneWidget);
        expect(find.text('7TV channel emote'), findsOneWidget);
        expect(find.text('by Juniper'), findsOneWidget);
        await screen.tap(find.text('Copy name'));
        expect(phone.system.clipboard, 'treeWave');
        expect(find.text('Copy name'), findsNothing);

        await screen.tapPicture('Moderator');
        expect(find.text('Twitch badge'), findsOneWidget);
        expect(find.text('Copy name'), findsNothing);
        await screen.tap(find.text('Copy image URL'));
        expect(phone.system.clipboard, 'https://example.com/Moderator.png');

        await screen.tapPicture('Moderator');
        await screen.tap(find.text('Open in browser'));
        expect(phone.links.opened.single, (
          url: 'https://example.com/Moderator.png',
          inApp: true,
        ));
      },
    );
  });

  testWidgets('tapping a hidden message shows it, and only that one', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await screen.receive([
        chatLine('Good morning'),
        chatLine('Hello again', id: 'message-2'),
        '@ban-duration=600;target-user-id=1001 '
            ':tmi.twitch.tv CLEARCHAT #mapletree :rowan',
      ]);
      await screen.tapText(
        '<message deleted>',
        within: screen.messageFinders.last,
      );

      expect(screen.messages.skip(2), [
        ['Timed out for 600 seconds', 'Rowan: <message deleted>'],
        ['Timed out for 600 seconds', 'Rowan: Hello again'],
      ]);
    });
  });

  testWidgets('tapping a name opens the sheet about that person', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await screen.receive([
        chatLine('Good morning'),
        chatLine('Hello', from: 'Willow', tags: {'user-id': '9001'}),
      ]);

      await screen.tapText('Willow');
      expect(
        find.byTooltip('Reply'),
        findsNothing,
        reason: "one's own name does nothing",
      );

      await screen.tapText('Rowan');
      expect(find.byTooltip('Reply'), findsOneWidget);
    });
  });

  testWidgets('someone without a display name can be tapped', (tester) async {
    await withChat(tester, (screen) async {
      await screen.receive([
        chatLine('Good morning', tags: {'display-name': ''}),
      ]);
      expect(screen.messages.last, ['rowan: Good morning']);
      await screen.tapText('rowan');
      expect(linesIn(find.byType(ChatUserModal)).first, 'rowan');
    });
  });

  testWidgets('tapping a message puts the keyboard and the emote menu away', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await screen.receive([chatLine('Good morning')]);
      await screen.type('hello');
      expect(screen.isTyping, isTrue);
      await screen.tap(screen.message('Good morning'));
      expect(screen.isTyping, isFalse);
      expect(screen.typed, 'hello');

      await screen.tap(find.byTooltip('Emote menu'));
      expect(find.text('Recent'), findsOneWidget);
      await screen.tap(screen.message('Good morning'));
      expect(find.text('Recent'), findsNothing);
    });
  });

  runWidgetCases('chat-screen/message_hold', (tester, c) async {
    await withChat(tester, signedIn: c.given['signedIn'] != false, (
      screen,
    ) async {
      await screen.receive([...c.given['lines']]);
      await screen.longPress(screen.messageFinders.last);

      final copied = screen.app.phone.system.clipboard;
      expect({
        'menu': [
          for (final item in find.byType(ListTile).evaluate())
            linesIn(find.byWidget(item.widget)).single,
        ],
        'copied': copied,
      }, c.then);
      expect(screen.notification, copied == null ? isNull : 'Message copied');
      expect(screen.app.phone.system.haptics, contains('lightImpact'));
    });
  });

  testWidgets('a message can be copied', (tester) async {
    await withChat(tester, (screen) async {
      await screen.receive([chatLine('Good morning')]);
      await screen.longPress(screen.message('Good morning'));
      await screen.tap(find.text('Copy message'));
      expect(screen.app.phone.system.clipboard, 'Good morning');
      expect(screen.notification, 'Message copied');
      expect(find.text('Copy message'), findsNothing);
      expect(screen.typed, isEmpty);
    });
  });

  testWidgets('a message can be copied into the text field, over what was '
      'there', (tester) async {
    await withChat(tester, (screen) async {
      await screen.receive([chatLine('Good morning')]);
      await screen.type('half a thought');
      await screen.longPress(screen.message('Good morning'));
      await screen.tap(find.text('Copy message and paste'));
      expect(screen.typed, 'Good morning');
      expect(screen.app.phone.system.clipboard, 'Good morning');
      expect(find.text('Copy message and paste'), findsNothing);
    });
  });

  runWidgetCase(
    'chat-screen/known-bugs',
    'the keyboard stays away when pasting a message',
    (tester, c) async {
      await withChat(tester, (screen) async {
        await screen.receive([chatLine('Good morning')]);
        await screen.longPress(screen.message('Good morning'));
        await screen.tap(find.text('Copy message and paste'));
        expect(screen.typed, 'Good morning');
        expect(screen.isTyping, isFalse);
      });
    },
  );

  testWidgets('with a chat delay a message is copied but not pasted', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await screen.receive([chatLine('Good morning')]);
      screen.app.settings.chatDelay = 8;
      await screen.longPress(screen.message('Good morning'));
      await screen.tap(find.text('Copy message and paste'));
      expect(screen.typed, isEmpty);
      expect(screen.app.phone.system.clipboard, 'Good morning');
      expect(
        screen.notification,
        'Chatting is disabled due to message delay (8s)',
      );
      expect(find.text('Copy message and paste'), findsNothing);
    });
  });

  testWidgets('without the video a chat delay does not stop pasting', (
    tester,
  ) async {
    await withChat(tester, settings: {'showVideo': false, 'chatDelay': 8.0}, (
      screen,
    ) async {
      await screen.receive([chatLine('Good morning')]);
      await screen.longPress(screen.message('Good morning'));
      await screen.tap(find.text('Copy message and paste'));
      expect(screen.typed, 'Good morning');
    });
  });

  testWidgets('a line can be drawn between messages', (tester) async {
    await withChat(tester, (screen) async {
      await screen.receive([chatLine('Good morning')]);
      Finder line() => find.descendant(
        of: screen.message('Good morning'),
        matching: find.byType(Divider),
      );
      expect(line(), findsNothing);
      screen.app.settings.showChatMessageDividers = true;
      await screen.settle();
      expect(line(), findsOneWidget);
    });
  });
}

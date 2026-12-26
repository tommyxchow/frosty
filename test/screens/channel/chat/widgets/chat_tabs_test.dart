import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_tabs.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_user_modal.dart';
import 'package:frosty/screens/channel/chat/widgets/reply_thread.dart';
import 'package:frosty/widgets/chat_input/chat_text_field.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:material_ui/material_ui.dart';

import '../chat_screen.dart';

Finder _chip(String name) => find.widgetWithText(InputChip, name);

/// The names in the bar above chat, left to right.
List<String> _chips() => [
  for (final chip in find.byType(InputChip).evaluate())
    linesIn(find.byWidget(chip.widget)).single,
];

/// The one that stands out.
String? _selected(WidgetTester tester) => [
  for (final chip in tester.widgetList<InputChip>(find.byType(InputChip)))
    if (chip.selected) linesIn(find.byWidget(chip)).single,
].singleOrNull;

bool _hasDot(WidgetTester tester, String name) => tester
    .widget<Badge>(
      find.descendant(of: _chip(name), matching: find.byType(Badge)),
    )
    .isLabelVisible;

Future<void> _openTabOptions(ChatScreen screen, String name) => screen.tap(
  find.descendant(of: _chip(name), matching: find.byTooltip('Tab options')),
);

Future<void> _waitForLeaving(ChatScreen screen, FakeConnection server) async {
  await screen.tester.pumpUntil(
    () => !server.isOpen,
    waitingFor: 'the app to leave',
  );
  await screen.settle();
}

/// Searches for [name] and chooses it. The menu is still open afterwards.
Future<void> _addBySearch(ChatScreen screen, String id, String name) async {
  screen.app.http.mock.onGet(
    'https://api.twitch.tv/helix/search/channels',
    (server) => server.reply(
      200,
      reply([
        {
          'id': id,
          'broadcaster_login': name.toLowerCase(),
          'display_name': name,
          'is_live': false,
          'started_at': '',
        },
      ]),
    ),
  );
  await screen.tap(find.byTooltip('More'));
  await screen.tap(find.text('Add chat'));
  await screen.tester.enterText(find.byType(TextField).last, name);
  await screen.settle();
  await screen.tap(find.widgetWithText(ListTile, name));
}

/// Holds the chat called [name] in the bar and drags it by [pixels].
Future<void> _move(ChatScreen screen, String name, double pixels) async {
  final tester = screen.tester;
  final finger = await tester.startGesture(tester.getCenter(_chip(name)));
  await tester.pump(kLongPressTimeout + kPressTimeout);
  await finger.moveBy(Offset(pixels / 2, 0));
  await tester.pump();
  await finger.moveBy(Offset(pixels / 2, 0));
  await tester.pump(const Duration(milliseconds: 300));
  await finger.up();
  await screen.settle();
}

Json _savedChat(String id, String name) => {
  'channelId': id,
  'channelLogin': name.toLowerCase(),
  'displayName': name,
};

void main() {
  testWidgets('one chat has no bar, and adding another shows both', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      expect(_chips(), isEmpty);
      await _addBySearch(screen, '1002', 'Fern');
      await screen.joined('fern');
      expect(find.text('Reconnect'), findsNothing, reason: 'the menu closes');
      expect(_chips(), ['MapleTree', 'Fern']);
      expect(_selected(tester), 'Fern');
    });
  });

  testWidgets('adding a chat that is open goes to it', (tester) async {
    await withChat(tester, (screen) async {
      await screen.addChat();
      await _addBySearch(screen, '2002', 'MapleTree');
      expect(
        find.text('That chat was already open').hitTestable(),
        findsOneWidget,
      );
      expect(_chips(), ['MapleTree', 'Fern']);
      expect(_selected(tester), 'MapleTree');
    });
  });

  testWidgets('ten chats are the most that can be open', (tester) async {
    await withChat(
      tester,
      settings: {
        'persistChatTabs': true,
        'secondaryTabs': [
          for (var i = 1; i <= 8; i++) _savedChat('300$i', 'Tree$i'),
        ],
      },
      (screen) async {
        await _addBySearch(screen, '1002', 'Fern');
        await screen.joined('fern');
        expect(screen.tabs.tabs, hasLength(10));

        await screen.tap(find.byTooltip('More').hitTestable());
        await screen.tap(find.text('Add chat'));
        expect(
          find.text('You can have up to 10 chats open').hitTestable(),
          findsOneWidget,
        );
        expect(find.text('Search for a channel'), findsNothing);
      },
    );
  });

  testWidgets('each chat shows its own messages and its own text', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      final fern = await screen.addChat();
      await screen.receive([
        chatLine('at the fern', channel: 'fern', tags: {'room-id': '1002'}),
      ], from: fern);
      expect(screen.messages.last, ['Rowan: at the fern']);
      await screen.type('unsent');
      await screen.tap(_chip('Fern'));
      expect(screen.typed, 'unsent', reason: 'it was open already');
      expect(screen.isTyping, isFalse, reason: 'the keyboard goes away');
      expect(
        screen.app.phone.system.haptics,
        isNot(contains('selectionClick')),
      );

      await screen.tap(_chip('MapleTree'));
      await screen.receive([chatLine('at the maple')]);
      expect(_selected(tester), 'MapleTree');
      expect(screen.messages.last, ['Rowan: at the maple']);
      expect(screen.typed, isEmpty);
      expect(screen.app.phone.system.haptics, contains('selectionClick'));

      await screen.tap(_chip('Fern'));
      expect(screen.messages.last, ['Rowan: at the fern']);
      expect(screen.typed, isEmpty, reason: 'leaving a chat drops its text');
    });
  });

  testWidgets('a dot marks a chat with something new', (tester) async {
    await withChat(tester, (screen) async {
      await screen.receive([chatLine('seen')]);
      await screen.addChat();
      expect(_hasDot(tester, 'MapleTree'), isFalse);
      await screen.receive([chatLine('new', id: 'message-2')]);
      expect(_hasDot(tester, 'MapleTree'), isTrue);
      expect(_hasDot(tester, 'Fern'), isFalse);

      await screen.tap(_chip('MapleTree'));
      expect(_hasDot(tester, 'MapleTree'), isFalse);
      await screen.tap(_chip('Fern'));
      expect(_hasDot(tester, 'MapleTree'), isFalse);
    });
  });

  testWidgets('a chat can be disconnected and connected again', (tester) async {
    await withChat(tester, (screen) async {
      final fern = await screen.addChat();
      expect(find.byTooltip('Chat options'), findsOneWidget);
      await _openTabOptions(screen, 'Fern');
      await screen.tap(find.text('Disconnect'));
      await _waitForLeaving(screen, fern);
      expect(_chips(), ['MapleTree', 'Fern']);
      expect(_selected(tester), 'MapleTree');
      expect(
        find.byTooltip('Chat options'),
        findsNothing,
        reason: 'there is nothing to merge',
      );

      await _openTabOptions(screen, 'Fern');
      expect(find.text('Disconnect'), findsNothing);
      expect(find.text('Remove'), findsOneWidget);
      await screen.tapAway();
      await screen.tap(_chip('Fern'));
      await screen.joined('fern');
      expect(_selected(tester), 'Fern');
    });
  });

  testWidgets('a chat can be removed, but not the first', (tester) async {
    await withChat(tester, (screen) async {
      final fern = await screen.addChat();
      expect(find.byTooltip('Tab options'), findsOneWidget);
      await _openTabOptions(screen, 'Fern');
      await screen.tap(find.text('Remove'));
      await _waitForLeaving(screen, fern);
      expect(_chips(), isEmpty);
      await screen.receive([chatLine('at the maple')]);
      expect(screen.messages.last, ['Rowan: at the maple']);
    });
  });

  testWidgets('chats from last time connect once they are opened', (
    tester,
  ) async {
    await withChat(
      tester,
      settings: {
        'persistChatTabs': true,
        'secondaryTabs': [_savedChat('1002', 'Fern')],
      },
      (screen) async {
        expect(_chips(), ['MapleTree', 'Fern']);
        expect(_selected(tester), 'MapleTree');
        expect(screen.app.sockets.chat.connections, hasLength(1));
        await screen.tap(_chip('Fern'));
        await screen.joined('fern');
      },
    );
  });

  testWidgets('added, moved and removed chats are remembered', (tester) async {
    await withChat(tester, settings: {'persistChatTabs': true}, (screen) async {
      List<String> saved() => [
        for (final chat in screen.app.settings.toJson()['secondaryTabs'])
          chat.displayName,
      ];
      expect(saved(), isEmpty);
      await screen.addChat();
      final ivy = await screen.addChat(id: '1003', name: 'Ivy');
      expect(saved(), ['Fern', 'Ivy']);
      await _move(screen, 'Ivy', -100);
      expect(saved(), ['Ivy', 'Fern']);
      await _openTabOptions(screen, 'Ivy');
      await screen.tap(find.text('Remove'));
      await _waitForLeaving(screen, ivy);
      expect(saved(), ['Fern']);
    });
  });

  testWidgets('holding a chat in the bar moves it, but never the first', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await screen.addChat();
      await screen.addChat(id: '1003', name: 'Ivy');
      await _move(screen, 'Ivy', -100);
      expect(_chips(), ['MapleTree', 'Ivy', 'Fern']);
      expect(_selected(tester), 'Ivy');
      await _move(screen, 'MapleTree', 200);
      expect(_chips(), ['MapleTree', 'Ivy', 'Fern']);
    });
  });

  testWidgets("coming back from Android's small window goes to the latest "
      'message', (tester) async {
    await withChat(tester, (screen) async {
      await screen.receive([for (var i = 0; i < 60; i++) chatLine('before $i')]);
      await tester.drag(screen.message('before'), const Offset(0, 300));
      await screen.settle();
      await screen.receive([chatLine('meanwhile')]);
      expect(find.text('1 new message'), findsOneWidget);

      // The small window has only the video.
      await screen.app.show(const SizedBox());
      await screen.app.show(
        Scaffold(body: ChatTabs(chatTabsStore: screen.tabs)),
      );
      await screen.settle();
      expect(find.byIcon(Icons.arrow_downward_rounded), findsNothing);
      expect(screen.messages.last.last, contains('meanwhile'));
    });
  });

  group('chats shown as one', () {
    /// Shows MapleTree's and Fern's chats as one, with Fern's open and a
    /// message in each.
    Future<void> withMerged(
      WidgetTester tester,
      Future<void> Function(ChatScreen screen, FakeConnection fern) body, {
      bool moderator = false,
    }) => withChat(tester, moderator: moderator, moderates: ['2002', '1002'], (
      screen,
    ) async {
      screen
        ..knows(userJson(id: '2002', name: 'MapleTree'))
        ..knows(userJson(id: '1002', name: 'Fern'));
      final fern = await screen.addChat();
      await screen.receive([
        chatLine(
          'second',
          channel: 'fern',
          id: 'fern-1',
          tags: {'room-id': '1002', 'tmi-sent-ts': '1767268801000'},
        ),
      ], from: fern);
      await screen.receive([
        chatLine('first', tags: {'tmi-sent-ts': '1767268800000'}),
        chatLine(
          'third',
          id: 'maple-2',
          tags: {'tmi-sent-ts': '1767268802000'},
        ),
      ]);
      await screen.toggleOption('Merge chats');
      await body(screen, fern);
    });

    List<List<String>> said(ChatScreen screen) => [
      for (final lines in screen.messages)
        if (lines.last.contains('Rowan')) lines,
    ];

    testWidgets('messages are in order and say where they are from', (
      tester,
    ) async {
      await withMerged(tester, (screen, fern) async {
        expect(said(screen), [
          ['[Sent from MapleTree] Rowan: first'],
          ['[Sent from Fern (current channel)] Rowan: second'],
          ['[Sent from MapleTree] Rowan: third'],
        ]);

        await screen.toggleOption('Merge chats');
        expect(said(screen), [
          ['Rowan: second'],
        ]);
      });
    });

    for (final (what, line, words) in [
      (
        'what changes in a room',
        '@msg-id=emote_only_on :tmi.twitch.tv NOTICE #{channel} '
            ':This room is now in emote-only mode.',
        'This room is now in emote-only mode.',
      ),
      (
        'a sub without a message',
        '@msg-id=sub;room-id={id};system-msg=Rowan\\ssubscribed.;'
            'tmi-sent-ts=4000000000000;user-id=1001 '
            ':tmi.twitch.tv USERNOTICE #{channel}',
        'Rowan subscribed.',
      ),
    ]) {
      testWidgets('$what says which chat it is about', (tester) async {
        await withMerged(tester, (screen, fern) async {
          String from(String channel, String id) => line
              .replaceAll('{channel}', channel)
              .replaceAll('{id}', id);
          List<String> shown() => [
            for (final lines in screen.messages)
              if (lines.join(' ').contains(words)) lines.join(' '),
          ];

          await screen.receive([from('mapletree', '2002')]);
          await screen.receive([from('fern', '1002')], from: fern);
          expect(shown(), [
            '[Sent from MapleTree] $words',
            '[Sent from Fern (current channel)] $words',
          ]);

          // Alone, a chat has nothing to tell apart.
          await screen.toggleOption('Merge chats');
          expect(shown(), [words]);
        });
      });
    }

    testWidgets('the chat that is picked is the one written to', (
      tester,
    ) async {
      await withMerged(tester, (screen, fern) async {
        expect(find.text('Chat in Fern'), findsOneWidget);
        await screen.type('hello');
        await screen.tap(_chip('MapleTree'));
        expect(find.text('Chat in MapleTree'), findsWidgets);
        expect(said(screen), hasLength(3));

        await screen.type('to the maple');
        await screen.tap(find.byTooltip('Send'));
        await tester.pumpUntilCaughtUp(screen.server);
        expect(
          screen.server.received,
          contains('PRIVMSG #mapletree :to the maple'),
        );
        expect(fern.received.where((l) => l.startsWith('PRIVMSG')), isEmpty);
      });
    });

    testWidgets('picking a chat that is still connecting keeps the keyboard', (
      tester,
    ) async {
      await withMerged(tester, (screen, fern) async {
        await screen.type('hello');
        screen.tabs.addTab(
          channelId: '3001',
          channelLogin: 'birch',
          displayName: 'Birch',
        );
        await screen.settle();
        expect(screen.typed, 'hello');
        expect(screen.isTyping, isTrue);

        final birch = await screen.joined('birch');
        expect(screen.isTyping, isTrue);
        await screen.tap(find.byTooltip('Send'));
        await tester.pumpUntilCaughtUp(birch);
        expect(birch.received, contains('PRIVMSG #birch :hello'));
      });
    });

    testWidgets('replying goes to the chat the message is from', (
      tester,
    ) async {
      await withMerged(tester, (screen, fern) async {
        await screen.longPress(screen.message('first'));
        await screen.tap(find.text('Reply to message'));
        expect(_selected(tester), 'MapleTree');
        expect(find.text('Reply in MapleTree'), findsWidgets);

        await screen.longPress(screen.message('second'));
        await screen.tap(find.text('Copy message to text box'));
        expect(_selected(tester), 'Fern');
        expect(screen.typed, 'second');

        await screen.tapText('Rowan', within: screen.message('first'));
        await screen.tap(find.byTooltip('Reply'));
        expect(_selected(tester), 'MapleTree');
        expect(screen.typed, '@rowan ');
      });
    });

    testWidgets('merging and splitting chats goes to the latest message', (
      tester,
    ) async {
      await withChat(tester, (screen) async {
        final fern = await screen.addChat();
        // After every welcome, which has the real time.
        const late = {'tmi-sent-ts': '4000000000000'};
        Future<void> fill(String login, FakeConnection from) => screen.receive([
          for (var i = 0; i < 60; i++)
            chatLine('$login $i', channel: login, id: '$login-$i', tags: late),
        ], from: from);
        await fill('mapletree', screen.server);
        await fill('fern', fern);
        final resume = find.byIcon(Icons.arrow_downward_rounded);
        Future<void> scrollUp() async {
          await tester.drag(screen.message('fern'), const Offset(0, 300));
          await screen.settle();
          expect(resume, findsOneWidget);
        }

        Future<void> expectFollowing(String text) async {
          expect(resume, findsNothing);
          await screen.receive([
            chatLine(
              text,
              channel: 'fern',
              id: text.replaceAll(' ', '-'),
              tags: late,
            ),
          ], from: fern);
          expect(screen.messages.last.last, contains(text));
        }

        await scrollUp();
        await screen.toggleOption('Merge chats');
        await expectFollowing('once merged');

        await screen.toggleOption('Merge chats');
        await expectFollowing('once split');

        await screen.toggleOption('Merge chats');
        await scrollUp();
        await screen.toggleOption('Merge chats');
        await expectFollowing('split while reading back');
      });
    });

    testWidgets('moderating acts in the chat the message is from', (
      tester,
    ) async {
      await withMerged(moderator: true, tester, (screen, fern) async {
        const url = 'https://api.twitch.tv/helix/moderation/bans';
        screen.app.http.mock.onPost(
          url,
          data: Matchers.any,
          (server) => server.reply(
            200,
            reply([
              {'user_id': '1001'},
            ]),
          ),
        );
        expect(_selected(tester), 'Fern');
        // The open chat is the only one that shows how it went.
        String? shown() => screen.chat.notification;
        await screen.longPress(screen.message('first'));
        await screen.tap(find.text('Ban'));
        expect(shown(), 'Rowan banned');

        screen.app.http.mock.onPost(
          url,
          data: Matchers.any,
          (server) => server.reply(400, {'message': 'Not this one.'}),
        );
        await screen.tapText('Rowan', within: screen.message('first'));
        await screen.tap(find.byTooltip('More').hitTestable());
        await screen.tap(find.text('Ban'));
        expect(shown(), "Couldn't ban Rowan. Not this one.");
        await screen.tapAway();
        await screen.longPress(screen.message('second'));
        await screen.tap(find.text('Ban'));
        expect(
          [
            for (final request in screen.app.http.requestsTo(url))
              request.uri.queryParameters['broadcaster_id'],
          ],
          ['2002', '2002', '1002'],
        );
      });
    });

    testWidgets("a sheet about the other chat's messages works for this one", (
      tester,
    ) async {
      await withMerged(tester, (screen, fern) async {
        await screen.receive([
          chatLine('see rowan@example.com', from: 'Oak', id: 'maple-3'),
          chatLine(
            '@Oak thanks',
            from: 'Ivy',
            id: 'maple-4',
            tags: {
              'reply-parent-msg-id': 'maple-3',
              'reply-parent-display-name': 'Oak',
              'reply-parent-user-login': 'oak',
              'reply-parent-msg-body': 'question',
            },
          ),
        ]);

        Future<void> tapTheLinkIn(Type sheet) async {
          screen.chat.updateNotification('');
          await screen.tapText('rowan@example.com', within: find.byType(sheet));
          expect(screen.chat.notification, 'Couldn\'t open "rowan@example.com"');
          await screen.tapAway();
        }

        await screen.tapText('Oak', within: screen.message('see rowan'));
        await tapTheLinkIn(ChatUserModal);
        await screen.tapText('question', within: screen.message('thanks'));
        await tapTheLinkIn(ReplyThread);

        await screen.tapText('question', within: screen.message('thanks'));
        await screen.longPress(
          find.descendant(
            of: find.byType(ReplyThread),
            matching: find.textContaining('thanks', findRichText: true),
          ),
        );
        await screen.tap(find.text('Reply to message'));
        expect(_selected(tester), 'MapleTree');
      });
    });

    testWidgets('the other chats can be made fainter', (tester) async {
      await withMerged(tester, (screen, fern) async {
        List<bool> faint() => [
          for (final text in ['first', 'second', 'third'])
            isFaint(screen.message(text)),
        ];
        expect(faint(), [false, false, false]);
        await screen.toggleOption('Focus current channel');
        expect(faint(), [true, false, true]);
        await screen.tap(_chip('MapleTree'));
        expect(faint(), [false, true, false]);
        expect(screen.app.settings.focusCurrentChannel, isTrue);
      });
    });

    testWidgets('removing the other chat ends it', (tester) async {
      await withMerged(tester, (screen, fern) async {
        await _openTabOptions(screen, 'Fern');
        await screen.tap(find.text('Remove'));
        await _waitForLeaving(screen, fern);
        expect(said(screen), [
          ['Rowan: first'],
          ['Rowan: third'],
        ]);
        expect(find.text('Chat'), findsOneWidget);
      });
    });
  });

  group('channels that stream together', () {
    String from(String id, String text) => chatLine(
      text,
      id: '$id-$text',
      tags: {'source-room-id': id, 'source-id': '$id-$text'},
    );

    /// MapleTree streaming with Fern and Ivy, and a message from each chat.
    Future<void> withTogether(
      WidgetTester tester,
      Future<void> Function(ChatScreen screen) body,
    ) => withChat(tester, (screen) async {
      final channels = {'2002': 'MapleTree', '1002': 'Fern', '1003': 'Ivy'};
      channels.forEach(
        (id, name) => screen.knows(userJson(id: id, name: name)),
      );
      answerSharedChat(screen.app.http, [...channels.keys], askedFor: '2002');
      await screen.receive([
        from('2002', 'maple'),
        from('1002', 'fern'),
        from('1003', 'ivy'),
      ]);
      await body(screen);
    });

    List<String> said(ChatScreen screen) => [
      for (final lines in screen.messages)
        if (lines.last.split(' Rowan: ') case [_, final text]) text,
    ];
    List<bool> faint(ChatScreen screen) => [
      for (final text in said(screen)) isFaint(screen.message(text)),
    ];

    testWidgets('the others are in the bar until it ends', (tester) async {
      await withTogether(tester, (screen) async {
        expect(_chips(), ['MapleTree', 'Fern', 'Ivy']);
        expect(screen.messages.last, ['[Sent from Ivy] Rowan: ivy']);
        // They keep their order.
        await _move(screen, 'Ivy', -100);
        expect(_chips(), ['MapleTree', 'Fern', 'Ivy']);

        await screen.receive([chatLine('alone again', id: 'message-9')]);
        expect(_chips(), isEmpty);
      });
    });

    testWidgets('tapping one makes the rest fainter', (tester) async {
      await withTogether(tester, (screen) async {
        expect(faint(screen), [false, false, false]);
        await screen.tap(_chip('Fern'));
        expect(faint(screen), [false, false, true]);
        await screen.tap(_chip('Ivy'));
        expect(faint(screen), [false, false, false]);
        await screen.tap(_chip('Fern'));
        await screen.tap(_chip('Ivy'));
        expect(faint(screen), [false, false, false]);
      });
    });

    testWidgets('one can be hidden and shown again', (tester) async {
      await withTogether(tester, (screen) async {
        Finder options() => find.descendant(
          of: _chip('Fern'),
          matching: find.byTooltip('Channel options'),
        );
        await screen.tap(options());
        await screen.tap(find.text('Hide channel'));
        expect(said(screen), ['maple', 'ivy']);

        await screen.tap(options());
        expect(find.text('Hide channel'), findsNothing);
        await screen.tap(find.text('Show channel'));
        expect(said(screen), ['maple', 'fern', 'ivy']);
      });
    });
  });

  testWidgets(
    'going back closes the emote menu, then the keyboard, then chat',
    (tester) async {
      await withChat(tester, (screen) async {
        Future<void> goBack() async {
          await tester.binding.handlePopRoute();
          await screen.settle();
        }

        await screen.tap(find.byTooltip('Emote menu'));
        expect(find.text('Recent'), findsOneWidget);
        await goBack();
        expect(find.text('Recent'), findsNothing);

        await screen.type('hello');
        await goBack();
        expect(screen.isTyping, isFalse);
        expect(find.byType(ChatTextField), findsOneWidget);
        expect(screen.typed, 'hello');

        await goBack();
        expect(find.byType(ChatTabs), findsNothing);
      });
    },
  );
}

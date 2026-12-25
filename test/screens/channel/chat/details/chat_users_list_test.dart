import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/chat/details/chat_users_list.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_user_modal.dart';
import 'package:material_ui/material_ui.dart';

import '../chat_screen.dart';

final Finder _list = find.byType(ChattersList);
final Finder _filter = find.widgetWithText(TextField, 'Filter chatters');

/// Lets [people] write, then opens the list of people in chat.
Future<void> _openList(ChatScreen screen, Iterable<String> people) async {
  await screen.receive([
    for (final (i, name) in people.indexed)
      chatLine('hi', from: name, id: 'message-$i'),
  ]);
  await screen.tap(find.byTooltip('More'));
  await screen.tap(find.text('Chatters'));
}

/// The text of the list, without the filter above it.
List<String> _shown() => linesIn(
  find.descendant(of: _list, matching: find.byType(CustomScrollView)),
);

/// Enough people that the list has to scroll.
final _crowd = [for (var i = 100; i < 160; i++) 'guest$i'];

void main() {
  runWidgetCases('chat-screen/chatters', (tester, c) async {
    await withChat(tester, (screen) async {
      await _openList(screen, [...c.given['wrote']]);
      if (c.given['typed'] case final String typed when typed.isNotEmpty) {
        await tester.enterText(_filter, typed);
        await screen.settle();
      }
      final shown = _shown();
      String? take(bool Function(String line) test) {
        final at = shown.indexWhere(test);
        return at == -1 ? null : shown.removeAt(at);
      }

      expect({
        'title': take(
          (line) => RegExp(r'^\d.* chatters? so far$').hasMatch(line),
        ),
        'message': take((line) => line.startsWith('No ')),
        'names': shown,
      }, c.then);
    });
  });

  testWidgets('the filter can be cleared, then left', (tester) async {
    await withChat(tester, (screen) async {
      await _openList(screen, ['Rowan', 'Fern']);
      expect(find.byTooltip('Cancel'), findsNothing);
      await screen.tap(_filter);
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.enterText(_filter, 'row');
      await screen.settle();
      expect(_shown(), ['rowan']);

      await screen.tap(find.byTooltip('Clear'));
      expect(_shown(), ['2 chatters so far', 'fern', 'rowan']);
      expect(tester.testTextInput.isVisible, isTrue);

      await screen.tap(find.byTooltip('Cancel'));
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.byTooltip('Cancel'), findsNothing);
      expect(_list, findsOneWidget);
    });
  });

  testWidgets('someone who writes later is listed after pulling down', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await _openList(screen, ['Rowan']);
      await screen.receive([chatLine('hi', from: 'Fern', id: 'message-9')]);
      expect(_shown(), ['1 chatter so far', 'rowan']);

      await tester.fling(find.text('rowan'), const Offset(0, 400), 1000);
      await screen.settle();
      await screen.settle();
      expect(_shown(), containsAllInOrder(['2 chatters so far', 'fern']));
      expect(screen.app.phone.system.haptics, contains('lightImpact'));
    });
  });

  testWidgets('the last name is clear of the navigation bar', (tester) async {
    tester.showNavigationBar();
    await withChat(tester, (screen) async {
      await _openList(screen, _crowd);
      await tester.expectLastClearOfNavigationBar(
        find.widgetWithText(InkWell, _crowd.last),
        list: find.descendant(
          of: _list,
          matching: find.byType(CustomScrollView),
        ),
      );
    });
  });

  testWidgets('a list with no names stays put above the navigation bar', (
    tester,
  ) async {
    tester.showNavigationBar();
    await withChat(tester, (screen) async {
      await _openList(screen, ['Rowan']);
      await tester.enterText(_filter, 'nobody');
      await screen.settle();
      await tester.drag(
        find.text('No matching chatters'),
        const Offset(0, -45),
      );
      await screen.settle();
      expect(find.byTooltip('Scroll to top'), findsNothing);
    });
  });

  testWidgets('a button goes back to the top of a long list', (tester) async {
    await withChat(tester, (screen) async {
      await _openList(screen, _crowd);
      expect(find.text('60 chatters so far'), findsOneWidget);
      expect(find.byTooltip('Scroll to top'), findsNothing);

      await tester.drag(find.text('guest110'), const Offset(0, -400));
      await screen.settle();
      expect(find.text('60 chatters so far').hitTestable(), findsNothing);
      await screen.tap(find.byTooltip('Scroll to top'));
      await screen.settle();
      expect(find.text('60 chatters so far').hitTestable(), findsOneWidget);
      expect(find.byTooltip('Scroll to top'), findsNothing);
    });
  });

  testWidgets('a long list starts at the top when it is opened again', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      await _openList(screen, _crowd);
      await tester.drag(find.text('guest110'), const Offset(0, -400));
      await screen.settle();
      expect(find.byTooltip('Scroll to top'), findsOneWidget);

      // Above the list, which is taller than most sheets.
      await tester.tapAt(const Offset(8, 40));
      await screen.settle();
      expect(_list, findsNothing);
      await screen.tap(find.text('Chatters'));
      expect(find.text('60 chatters so far').hitTestable(), findsOneWidget);
      expect(find.byTooltip('Scroll to top'), findsNothing);
    });
  });

  testWidgets('tapping someone looks them up and opens their sheet', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      screen.knows(userJson());
      await _openList(screen, ['Rowan', 'Fern']);
      await screen.tap(find.text('rowan'));
      final [name, ...said] = linesIn(find.byType(ChatUserModal));
      expect(name, 'Rowan');
      expect(said.single, endsWith('Rowan: hi'));
    });
  });

  testWidgets('tapping someone opens them after someone new wrote', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      screen.knows(userJson());
      screen.knows(userJson(id: '1004', name: 'Mia'));
      await _openList(screen, ['Fern', 'Rowan']);
      await screen.receive([chatLine('hi', from: 'Mia', id: 'message-9')]);
      await screen.tap(find.text('rowan'));
      expect(linesIn(find.byType(ChatUserModal)).first, 'Rowan');
    });
  });

  testWidgets('going far down a long list only draws the names that show', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      screen.chat.chatDetailsStore.chatUsers.addAll([
        for (var i = 10000; i < 15000; i++) 'guest$i',
      ]);
      await _openList(screen, []);

      var drawn = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget case Text(
          :final data?,
        ) when data.startsWith('guest')) {
          drawn++;
        }
      };
      final position = screen.chat.chatDetailsStore.scrollController.position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      debugOnRebuildDirtyWidget = null;

      expect(find.text('guest14999'), findsOneWidget);
      expect(drawn, lessThan(60));
    });
  });

  testWidgets('a long name shows in full with large text', (tester) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await withChat(tester, (screen) async {
      const long = 'wwwwillowtreewatcher12345';
      await _openList(screen, [long, 'Fern']);
      for (final scale in [1.0, 2.0, 3.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await screen.settle();
        final name = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.text(long), matching: find.byType(RichText)),
        );
        expect(
          name.size.height,
          name.getMaxIntrinsicHeight(name.size.width),
          reason: 'at $scale',
        );
      }
    });
  });

  testWidgets('tapping someone who no longer exists says so', (tester) async {
    await withChat(tester, (screen) async {
      screen.doesNotKnow('rowan');
      await _openList(screen, ['Rowan']);
      await screen.tap(find.text('rowan'));
      expect(screen.notification, 'There\'s no one named "rowan"');
      expect(find.byType(ChatUserModal), findsNothing);
      expect(_list, findsNothing, reason: 'it would cover what chat says');
    });
  });

  testWidgets('a lookup that fails late leaves the sheet of somebody else', (
    tester,
  ) async {
    await withChat(tester, (screen) async {
      screen.knows(userJson());
      screen.app.http.mock.onGet(
        usersUrl,
        queryParameters: {'login': 'fern'},
        (server) =>
            server.reply(200, reply([]), delay: const Duration(seconds: 5)),
      );
      await _openList(screen, ['Rowan', 'Fern']);
      await screen.tap(find.text('fern'));
      await screen.tap(find.text('rowan'));
      expect(find.byType(ChatUserModal), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await screen.settle();
      expect(screen.notification, 'There\'s no one named "fern"');
      expect(find.byType(ChatUserModal), findsOneWidget);
    });
  });
}

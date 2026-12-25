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
          (line) =>
              line.endsWith('chatters found') && line.startsWith(RegExp(r'\d')),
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
      expect(_shown(), ['2 chatters found', 'fern', 'rowan']);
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
      expect(_shown(), ['1 chatters found', 'rowan']);

      await tester.fling(find.text('rowan'), const Offset(0, 400), 1000);
      await screen.settle();
      await screen.settle();
      expect(_shown(), containsAllInOrder(['2 chatters found', 'fern']));
      expect(screen.app.phone.system.haptics, contains('lightImpact'));
    });
  });

  testWidgets('a button goes back to the top of a long list', (tester) async {
    await withChat(tester, (screen) async {
      await _openList(screen, _crowd);
      expect(find.text('60 chatters found'), findsOneWidget);
      expect(find.byTooltip('Scroll to top'), findsNothing);

      await tester.drag(find.text('guest110'), const Offset(0, -400));
      await screen.settle();
      expect(find.text('60 chatters found').hitTestable(), findsNothing);
      await screen.tap(find.byTooltip('Scroll to top'));
      await screen.settle();
      expect(find.text('60 chatters found').hitTestable(), findsOneWidget);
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
      expect(find.text('60 chatters found').hitTestable(), findsOneWidget);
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

  runWidgetCase(
    'chat-screen/known-bugs',
    'tapping someone who no longer exists does nothing',
    (tester, c) async {
      await withChat(tester, (screen) async {
        screen.doesNotKnow('rowan');
        await _openList(screen, ['Rowan']);
        expect(
          await crashesFrom(tester, () => screen.tap(find.text('rowan'))),
          hasLength(1),
        );
        expect(find.byType(ChatUserModal), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        expect(screen.notification, isNull);
        expect(_list, findsOneWidget);
      });
    },
  );
}

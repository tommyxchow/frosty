import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/cases.dart';
import '../../support/test_app.dart';
import 'settings_pages.dart';

void main() {
  final field = find.byType(TextField);
  final words = find.descendant(
    of: find.byType(BottomSheet),
    matching: find.byType(ListTile),
  );

  Future<void> openWords(TestApp app) async {
    await openPage(app, 'Chat', size: phonePortrait);
    await tapRow(app.tester, 'Muted keywords');
  }

  /// What the list shows, from the top.
  List<String> listed(WidgetTester tester) => [
    for (final tile in tester.widgetList<ListTile>(words))
      (tile.title! as Text).data!,
  ];

  Future<void> tapAdd(WidgetTester tester) =>
      tester.tap(find.descendant(of: field, matching: find.byType(IconButton)));

  Future<void> tapRemove(WidgetTester tester, int index) => tester.tap(
    find.descendant(of: words.at(index), matching: find.byType(IconButton)),
  );

  runWidgetCases('settings/muted_words', (tester, c) async {
    await withApp(tester, settings: {'mutedWords': c.given['saved']}, (
      app,
    ) async {
      await openWords(app);
      expect(listed(tester), c.given['saved']);

      var listedLast = listed(tester);
      for (final step in c.when) {
        switch (step) {
          case {'type': final String text}:
            await tester.enterText(field, text);
          case {'remove': final int index}:
            await tapRemove(tester, index);
          case 'tap add':
            await tapAdd(tester);
          case 'press done':
            await tester.showKeyboard(field);
            await tester.testTextInput.receiveAction(TextInputAction.done);
          case 'close':
            await tester.tapAt(const Offset(5, 5));
          case 'undo':
            await tester.tap(find.text('Undo'));
          default:
            throw ArgumentError('$step');
        }
        await tester.pumpAndSettle();
        if (field.evaluate().isNotEmpty) listedLast = listed(tester);
      }

      if (field.evaluate().isEmpty) {
        await tapRow(tester, 'Muted keywords');
        listedLast = listed(tester);
      }
      expect(listedLast, c.then['listed']);
      expect(savedSettings(app)['mutedWords'], c.then['listed']);
    });
  });

  testWidgets('an empty list says so, until there is a word', (tester) async {
    await withApp(tester, (app) async {
      await openWords(app);
      expect(find.text('No muted keywords'), findsOneWidget);
      await tester.enterText(field, 'apples');
      await tapAdd(tester);
      await tester.pumpAndSettle();
      expect(find.text('No muted keywords'), findsNothing);
      await tapRemove(tester, 0);
      await tester.pumpAndSettle();
      expect(find.text('No muted keywords'), findsOneWidget);
    });
  });

  testWidgets('adding a word empties the box and puts the keyboard away', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await openWords(app);
      await tester.enterText(field, 'apples');
      expect(tester.testTextInput.isVisible, isTrue);
      await tapAdd(tester);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'apples'), findsNothing);
      expect(tester.testTextInput.isVisible, isFalse);
    });
  });

  testWidgets('the button puts the keyboard away when nothing is typed', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await openWords(app);
      await tester.showKeyboard(field);
      expect(tester.testTextInput.isVisible, isTrue);
      await tapAdd(tester);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);
    });
  });

  // Bug: the button is still called "Cancel" once something is typed, so a
  // screen reader says "Cancel" on the button that adds the word. It should be
  // "Add keyword" as soon as there is text.
  testWidgets('the button keeps its name while typing', (tester) async {
    await withApp(tester, (app) async {
      await openWords(app);
      expect(find.byTooltip('Cancel'), findsOneWidget);
      await tester.enterText(field, 'apples');
      await tester.pumpAndSettle();
      expect(find.byTooltip('Cancel'), findsOneWidget);
      expect(find.byTooltip('Add keyword'), findsNothing);
    });
  });

  // Bug: every keystroke throws away where the cursor was and the letters still
  // being composed. Typing in the middle of a word jumps to its end, and
  // Japanese or Korean keyboards lose the unfinished word. Both should stay.
  testWidgets('typing in the middle of a word loses the place', (tester) async {
    await withApp(tester, (app) async {
      await openWords(app);
      await tester.showKeyboard(field);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'apXples',
          selection: TextSelection.collapsed(offset: 3),
          composing: TextRange(start: 0, end: 3),
        ),
      );
      await tester.pump();
      final value = tester.widget<TextField>(field).controller!.value;
      expect(value.text, 'apXples');
      expect(value.selection.baseOffset, isNot(3));
      expect(value.composing, TextRange.empty);
    });
  });

  // Bug: the offer to undo shows on the page behind the list, where the list
  // covers it. It should be reachable without closing the list.
  testWidgets(
    'undo is out of reach until the list is closed, and waits there',
    (tester) async {
      await withApp(
        tester,
        settings: {
          'mutedWords': ['apples'],
        },
        (app) async {
          await openWords(app);
          await tapRemove(tester, 0);
          await tester.pumpAndSettle();
          expect(find.text("Removed 'apples'"), findsOneWidget);
          expect(find.text('Undo').hitTestable(), findsNothing);

          await tester.pump(const Duration(minutes: 1));
          await tester.tapAt(const Offset(5, 5));
          await tester.pumpAndSettle();
          expect(find.text('Undo').hitTestable(), findsOneWidget);
          await tester.tap(find.text('Undo'));
          await tester.pumpAndSettle();
          expect(app.settings.mutedWords, ['apples']);
          expect(find.text("Removed 'apples'"), findsNothing);
        },
      );
    },
  );

  testWidgets('a long list scrolls to its last word', (tester) async {
    final many = [for (var i = 1; i <= 60; i++) 'keyword $i'];
    await withApp(tester, settings: {'mutedWords': many}, (app) async {
      await openWords(app);
      expect(find.text('keyword 60'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('keyword 60'),
        400,
        scrollable: find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(Scrollable),
            )
            .last,
      );
      await tester.pumpAndSettle();
      await tapRemove(tester, words.evaluate().length - 1);
      await tester.pumpAndSettle();
      expect(app.settings.mutedWords, many.sublist(0, 59));
    });
  });
}

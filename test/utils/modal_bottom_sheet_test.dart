import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/utils/modal_bottom_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

/// A chat box with a button that opens a sheet. Returns what the sheets were
/// closed with.
Future<List<String?>> _show(
  TestApp app, {
  bool canDismiss = true,
  Widget sheet = const Text('The sheet'),
}) async {
  final closedWith = <String?>[];
  await app.show(
    Scaffold(
      body: Column(
        children: [
          const TextField(key: Key('message')),
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => closedWith.add(
                await showModalBottomSheetWithProperFocus<String>(
                  context: context,
                  isDismissible: canDismiss,
                  enableDrag: canDismiss,
                  builder: (context) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      sheet,
                      TextButton(
                        onPressed: () => Navigator.pop(context, 'oak'),
                        child: const Text('Oak'),
                      ),
                    ],
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ],
      ),
    ),
  );
  return closedWith;
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opening a sheet puts the keyboard away, and closing it does not '
      'bring the keyboard back', (tester) async {
    await withApp(tester, (app) async {
      final closedWith = await _show(app);
      await tester.tap(find.byKey(const Key('message')));
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);

      await _open(tester);
      expect(tester.testTextInput.isVisible, isFalse);

      await tester.tap(find.text('Oak'));
      await tester.pumpAndSettle();
      expect(closedWith, ['oak']);
      expect(tester.testTextInput.isVisible, isFalse);
    });
  });

  testWidgets('closing a sheet while typing in it puts the keyboard away', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await _show(app, sheet: const TextField(key: Key('search')));
      await _open(tester);
      await tester.tap(find.byKey(const Key('search')));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);

      await tester.tap(find.text('Oak'));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);
    });
  });

  // Bug: the keyboard should stay away, as it does when nothing was typed in
  // the sheet.
  testWidgets('after typing in a message and then in a sheet, closing the '
      'sheet goes back to typing the message', (tester) async {
    await withApp(tester, (app) async {
      await _show(app, sheet: const TextField(key: Key('search')));
      await tester.tap(find.byKey(const Key('message')));
      await tester.pump();
      await _open(tester);
      await tester.tap(find.byKey(const Key('search')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Oak'));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      tester.testTextInput.enterText('Hello');
      await tester.pump();
      expect(find.text('Hello'), findsOneWidget);
    });
  });

  testWidgets('a tap beside a sheet or a swipe down closes it with no answer', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final closedWith = await _show(app);
      await _open(tester);
      await tester.tapAt(const Offset(200, 50));
      await tester.pumpAndSettle();
      expect(find.text('The sheet'), findsNothing);

      await _open(tester);
      await tester.fling(find.text('The sheet'), const Offset(0, 300), 1500);
      await tester.pumpAndSettle();
      expect(find.text('The sheet'), findsNothing);
      expect(closedWith, [null, null]);
    });
  });

  testWidgets(
    'a sheet that needs an answer ignores taps beside it and swipes',
    (tester) async {
      await withApp(tester, (app) async {
        final closedWith = await _show(app, canDismiss: false);
        await _open(tester);
        await tester.tapAt(const Offset(200, 50));
        await tester.pumpAndSettle();
        await tester.fling(find.text('The sheet'), const Offset(0, 300), 1500);
        await tester.pumpAndSettle();
        expect(find.text('The sheet'), findsOneWidget);
        expect(closedWith, isEmpty);
      });
    },
  );
}

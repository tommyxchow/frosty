import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/widgets/frosty_dialog.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

/// Opens a dialog and returns the answers it was closed with. Tapping beside it
/// answers null.
Future<List<String?>> _open(
  WidgetTester tester,
  TestApp app, {
  String? message = 'This takes a moment.',
  Widget? content,
  List<String>? answers = const ['No', 'Yes'],
  Size size = phonePortrait,
  double textScale = 1,
  bool rightToLeft = false,
}) async {
  final given = <String?>[];
  await app.show(
    Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () async => given.add(
            await showDialog<String>(
              context: context,
              builder: (context) => FrostyDialog(
                title: 'Plant a tree?',
                message: message,
                content: content,
                actions: answers == null
                    ? null
                    : [
                        for (final answer in answers)
                          TextButton(
                            onPressed: () => Navigator.pop(context, answer),
                            child: Text(answer),
                          ),
                      ],
              ),
            ),
          ),
          child: const Text('Open'),
        ),
      ),
    ),
    size: size,
    textScale: textScale,
    rightToLeft: rightToLeft,
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return given;
}

void main() {
  testWidgets('a dialog shows its question and closes with the answer tapped', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final given = await _open(tester, app, content: const Text('An oak.'));
      expect(find.text('Plant a tree?'), findsOneWidget);
      expect(find.text('This takes a moment.'), findsOneWidget);
      expect(find.text('An oak.'), findsOneWidget);

      await tester.tap(find.text('Yes'));
      await tester.pumpAndSettle();
      expect(given, ['Yes']);
      expect(find.text('Plant a tree?'), findsNothing);
    });
  });

  testWidgets('a dialog with nothing but a title closes with a tap beside it', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final given = await _open(tester, app, message: null, answers: null);
      expect(find.text('Plant a tree?'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(given, [null]);
      expect(find.text('Plant a tree?'), findsNothing);
    });
  });

  for (final rightToLeft in [false, true]) {
    testWidgets('a long question in large text still lets you reach every '
        'answer${rightToLeft ? ', right to left' : ''}', (tester) async {
      await withApp(tester, (app) async {
        final given = await _open(
          tester,
          app,
          message: 'A tree needs water, light and time. ' * 10,
          answers: ['Not today', 'Ask me later', 'Plant it'],
          size: phoneLandscape,
          textScale: 2,
          rightToLeft: rightToLeft,
        );
        await tester.ensureVisible(find.text('Plant it'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Plant it'));
        await tester.pumpAndSettle();
        expect(given, ['Plant it']);
      });
    });
  }
}

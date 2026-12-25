import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/widgets/frosty_app_bar.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  testWidgets('the back button of a page returns to the one before', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await app.show(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(
                    appBar: FrostyAppBar(
                      title: Text('Connect'),
                      actions: [Text('Help')],
                    ),
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Connect'), findsOneWidget);
      expect(find.text('Help'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('Connect'), findsNothing);
    });
  });
}

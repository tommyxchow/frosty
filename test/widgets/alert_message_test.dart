import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/widgets/alert_message.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  testWidgets(
    'a notice with a link to try something else opens it when tapped',
    (tester) async {
      await withApp(tester, (app) async {
        var tapped = 0;
        await app.show(
          Scaffold(
            body: AlertMessage(
              message: 'Unable to open',
              trailingIcon: Icons.open_in_browser_rounded,
              onTrailingIconPressed: () => tapped++,
            ),
          ),
        );
        await tester.tap(find.byIcon(Icons.open_in_browser_rounded));
        expect(tapped, 1);
      });
    },
  );

  for (final vertical in [false, true]) {
    testWidgets('a long message in large text wraps instead of running off, '
        '${vertical ? 'under' : 'beside'} its icon', (tester) async {
      await withApp(tester, (app) async {
        final message = 'A tree needs water, light and time. ' * 4;
        for (final rightToLeft in [false, true]) {
          await app.show(
            Scaffold(
              body: AlertMessage(
                message: message,
                vertical: vertical,
                trailingIcon: Icons.refresh,
              ),
            ),
            size: const Size(320, 568),
            textScale: 2,
            rightToLeft: rightToLeft,
          );
          final text = tester.getRect(find.text(message));
          expect(text.left, greaterThanOrEqualTo(0));
          expect(text.right, lessThanOrEqualTo(320));
        }
      });
    });
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/widgets/expandable_section_header.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  testWidgets('tapping a section title opens and closes it, with a tick', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      var expanded = false;
      await app.show(
        Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                ExpandableSectionHeader(
                  'Offline',
                  isExpanded: expanded,
                  onToggle: () => setState(() => expanded = !expanded),
                ),
                if (expanded) const Text('Rowan'),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text('OFFLINE'));
      await tester.pumpAndSettle();
      expect(find.text('Rowan'), findsOneWidget);
      expect(app.phone.system.haptics, ['selectionClick']);

      await tester.tap(find.text('OFFLINE'));
      await tester.pumpAndSettle();
      expect(find.text('Rowan'), findsNothing);
    });
  });
}

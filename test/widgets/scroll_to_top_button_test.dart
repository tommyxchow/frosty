import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/widgets/scroll_to_top_button.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  testWidgets('the button brings a long list back to its first row', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final controller = ScrollController(initialScrollOffset: 3000);
      app.onClose(controller.dispose);
      await app.show(
        Scaffold(
          body: ListView.builder(
            controller: controller,
            itemExtent: 50,
            itemCount: 200,
            itemBuilder: (context, index) => Text('Row $index'),
          ),
          floatingActionButton: ScrollToTopButton(scrollController: controller),
        ),
      );
      expect(find.text('Row 0'), findsNothing);
      // What a screen reader says for it.
      expect(
        tester.getSemantics(find.byType(FilledButton)).tooltip,
        'Scroll to top',
      );
      await tester.tap(find.byTooltip('Scroll to top'));
      await tester.pumpAndSettle();
      expect(find.text('Row 0'), findsOneWidget);
    });
  });
}

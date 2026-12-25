import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/widgets/frosty_page_view.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

Widget _pages(
  List<String> names, {
  Map<int, Widget> actions = const {},
  double height = 400,
}) => Scaffold(
  body: Align(
    alignment: Alignment.topCenter,
    child: SizedBox(
      height: height,
      child: FrostyPageView(
        headers: names,
        tabActions: actions,
        children: [for (final name in names) Text('$name page')],
      ),
    ),
  ),
);

void main() {
  testWidgets('tapping a tab or swiping shows its page', (tester) async {
    await withApp(tester, (app) async {
      await app.show(_pages(['Oak', 'Elm', 'Fir']));
      expect(find.text('Oak page'), findsOneWidget);
      expect(find.text('Elm page'), findsNothing);

      await tester.tap(find.text('Fir'));
      await tester.pumpAndSettle();
      expect(find.text('Fir page'), findsOneWidget);
      expect(find.text('Oak page'), findsNothing);

      await tester.fling(find.text('Fir page'), const Offset(300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Elm page'), findsOneWidget);
    });
  });

  testWidgets('a button that belongs to one tab shows only on that tab', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await app.show(
        _pages(['Oak', 'Elm'], actions: {1: const Text('Water it')}),
      );
      expect(find.text('Water it'), findsNothing);

      await tester.tap(find.text('Elm'));
      await tester.pumpAndSettle();
      expect(find.text('Water it'), findsOneWidget);

      await tester.tap(find.text('Oak'));
      await tester.pumpAndSettle();
      expect(find.text('Water it'), findsNothing);
    });
  });

  testWidgets('a tab that arrives late can be opened, and starts over at the '
      'first tab', (tester) async {
    await withApp(tester, (app) async {
      await app.show(_pages(['Oak', 'Elm']));
      await tester.tap(find.text('Elm'));
      await tester.pumpAndSettle();

      await app.show(
        _pages(['Oak', 'Elm', 'Fir'], actions: {2: const Text('Water it')}),
      );
      await tester.pumpAndSettle();
      expect(find.text('Oak page'), findsOneWidget);

      await tester.tap(find.text('Fir'));
      await tester.pumpAndSettle();
      expect(find.text('Fir page'), findsOneWidget);
      expect(find.text('Water it'), findsOneWidget);
    });
  });

  testWidgets('the open tab stays open when the tabs only change their names', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await app.show(_pages(['Oak', 'Elm']));
      await tester.tap(find.text('Elm'));
      await tester.pumpAndSettle();
      await app.show(_pages(['Oak', 'Fir']));
      await tester.pumpAndSettle();
      expect(find.text('Fir page'), findsOneWidget);
    });
  });

  // A panel that slides open passes through every height.
  testWidgets('the tabs wait until there is room for them', (tester) async {
    await withApp(tester, (app) async {
      for (final height in [0.0, 1.0, 48.0, 48.9]) {
        await app.show(_pages(['Oak', 'Elm'], height: height));
        expect(find.text('Oak'), findsNothing, reason: '$height high');
      }
      await app.show(_pages(['Oak', 'Elm'], height: 49));
      expect(find.text('Oak'), findsOneWidget);
    });
  });
}

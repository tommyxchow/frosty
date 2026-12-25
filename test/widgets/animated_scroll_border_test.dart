import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/widgets/animated_scroll_border.dart';
import 'package:material_ui/material_ui.dart';

import '../support/cases.dart';

const _listHeight = 200.0;

Widget _list(
  ScrollController controller, {
  double scrollable = 500,
  bool reverse = false,
}) => SizedBox(
  height: _listHeight,
  child: SingleChildScrollView(
    controller: controller,
    reverse: reverse,
    child: SizedBox(height: _listHeight + scrollable),
  ),
);

Future<void> _show(WidgetTester tester, List<Widget> children) async {
  await tester.pumpWidget(MaterialApp(home: Column(children: children)));
  await tester.pumpAndSettle();
}

/// A hidden line is still there, only see-through, so nothing below it jumps.
bool _lineShows(WidgetTester tester) =>
    tester.widget<Divider>(find.byType(Divider)).color != Colors.transparent;

ScrollController _controller() {
  final controller = ScrollController();
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  runWidgetCases('settings/scroll_line', (tester, c) async {
    final controller = _controller();
    final reverse = c.given['startsAtBottom'] as bool? ?? false;
    await _show(tester, [
      AnimatedScrollBorder(
        scrollController: controller,
        position: c.given['line'] == 'above'
            ? ScrollBorderPosition.top
            : ScrollBorderPosition.bottom,
        isReversed: reverse,
      ),
      _list(
        controller,
        scrollable: (c.given['scrollable'] as num).toDouble(),
        reverse: reverse,
      ),
    ]);
    controller.jumpTo((c.given['scrolled'] as num).toDouble());
    await tester.pumpAndSettle();
    expect(_lineShows(tester), c.then['lineShows']);
  });

  for (final (position, shows) in [
    (ScrollBorderPosition.top, false),
    (ScrollBorderPosition.bottom, true),
  ]) {
    testWidgets('before its list is there, the ${position.name} line is '
        '${shows ? 'shown' : 'hidden'}', (tester) async {
      await _show(tester, [
        AnimatedScrollBorder(
          scrollController: _controller(),
          position: position,
        ),
      ]);
      expect(_lineShows(tester), shows);
    });

    testWidgets(
      'while two lists share one scroll position, the ${position.name} line is '
      '${shows ? 'shown' : 'hidden'} instead of crashing',
      (tester) async {
        final controller = _controller();
        final line = AnimatedScrollBorder(
          scrollController: controller,
          position: position,
        );
        await _show(tester, [line, _list(controller)]);
        // Leaves the line in the other state first, so it has to change back.
        controller.jumpTo(500);
        await tester.pumpAndSettle();
        expect(_lineShows(tester), !shows);

        await _show(tester, [line, _list(controller), _list(controller)]);
        controller.jumpTo(250);
        await tester.pumpAndSettle();
        expect(_lineShows(tester), shows);
      },
    );
  }

  testWidgets('a line given another list follows that one', (tester) async {
    final first = _controller();
    final second = _controller();
    Future<void> follow(ScrollController controller) => _show(tester, [
      AnimatedScrollBorder(scrollController: controller),
      Row(
        children: [
          Expanded(child: _list(first)),
          Expanded(child: _list(second)),
        ],
      ),
    ]);

    await follow(first);
    second.jumpTo(100);
    await tester.pumpAndSettle();
    expect(_lineShows(tester), isFalse);

    await follow(second);
    expect(_lineShows(tester), isTrue);

    second.jumpTo(0);
    await tester.pumpAndSettle();
    first.jumpTo(100);
    await tester.pumpAndSettle();
    expect(_lineShows(tester), isFalse);
  });
}

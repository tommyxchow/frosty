import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/widgets/measure_size.dart';

void main() {
  // Chat leaves room under its last message for however tall the input is.
  testWidgets('a size is told once at first and again only when it changes', (
    tester,
  ) async {
    final sizes = <Size>[];
    Future<void> show(
      double height, {
      double gap = 0,
      ValueChanged<Size>? onChange,
    }) => tester.pumpWidget(
      Center(
        child: MeasureSize(
          onChange: onChange ?? sizes.add,
          child: Padding(
            padding: EdgeInsets.only(top: gap),
            child: SizedBox(width: 100, height: height - gap),
          ),
        ),
      ),
    );

    await show(40);
    expect(sizes, [const Size(100, 40)]);
    // Laid out again, with the same outcome.
    await show(40, gap: 10);
    expect(sizes, hasLength(1));
    await show(80);
    expect(sizes, [const Size(100, 40), const Size(100, 80)]);

    final later = <Size>[];
    await show(20, onChange: later.add);
    expect(later, [const Size(100, 20)]);
    expect(sizes, hasLength(2));
  });

  testWidgets('a screen can redraw itself when told a size', (tester) async {
    var told = Size.zero;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: StatefulBuilder(
          builder: (context, setState) => Column(
            children: [
              MeasureSize(
                onChange: (size) => setState(() => told = size),
                child: const SizedBox(width: 100, height: 40),
              ),
              Text('${told.height}'),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('40.0'), findsOneWidget);
  });
}

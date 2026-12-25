import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/widgets/draggable_divider.dart';
import 'package:material_ui/material_ui.dart';

import '../support/cases.dart';
import '../support/fake_phone.dart';

void main() {
  runWidgetCases('channel/divider', (tester, c) async {
    final system = fakeSystem();
    final shares = <double>[];
    await tester.pumpWidget(
      _Split(
        width: (c.given['screenWidth'] as num).toDouble(),
        share: (c.given['chatShare'] as num).toDouble(),
        chatOnLeft: c.given['chatSide'] == 'left',
        onShare: shares.add,
      ),
    );

    TestGesture? finger;
    for (final step in c.when) {
      if (step['liftFinger'] == true) {
        await finger!.up();
        finger = null;
        continue;
      }
      finger ??= await tester.startGesture(
        tester.getCenter(find.byType(DraggableDivider)),
      );
      await finger.moveBy(
        Offset(
          (step['drag'] as num).toDouble(),
          (step['down'] as num? ?? 0).toDouble(),
        ),
      );
      await tester.pump();
    }
    await finger?.up();

    expect(shares, [
      for (final share in c.then['chatShare']) closeTo(share as num, 1e-9),
    ]);
    expect(system.haptics, List.filled(c.then['vibrations'], 'lightImpact'));
  });

  testWidgets('a drag says when it starts and when it ends', (tester) async {
    fakeSystem();
    final events = <String>[];
    await tester.pumpWidget(
      _Split(
        width: 1000,
        share: 0.3,
        onShare: (_) => events.add('moved'),
        onStart: () => events.add('started'),
        onEnd: () => events.add('ended'),
      ),
    );

    final finger = await tester.startGesture(
      tester.getCenter(find.byType(DraggableDivider)),
    );
    await finger.moveBy(const Offset(30, 0));
    expect(events, ['started', 'moved']);
    await finger.up();
    expect(events, ['started', 'moved', 'ended']);
  });

  testWidgets('a hidden handle can still be dragged, and shows a line while it '
      'is', (tester) async {
    fakeSystem();
    final shares = <double>[];
    await tester.pumpWidget(
      _Split(width: 1000, share: 0.3, showHandle: false, onShare: shares.add),
    );
    final divider = find.byType(DraggableDivider);
    expect(divider, isNot(paints..rrect()));

    final finger = await tester.startGesture(tester.getCenter(divider));
    await finger.moveBy(const Offset(30, 0));
    await tester.pump();
    expect(divider, paints..rrect());
    expect(shares, hasLength(1));

    await finger.up();
    await tester.pump();
    expect(divider, isNot(paints..rrect()));
  });

  testWidgets('a mouse over it shows a line, even with the handle hidden', (
    tester,
  ) async {
    await tester.pumpWidget(
      _Split(width: 1000, share: 0.3, showHandle: false, onShare: (_) {}),
    );
    final divider = find.byType(DraggableDivider);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    expect(divider, isNot(paints..rrect()));

    await mouse.moveTo(tester.getCenter(divider));
    await tester.pump();
    expect(divider, paints..rrect());

    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(divider, isNot(paints..rrect()));
  });

  testWidgets('the handle shows when it is asked for', (tester) async {
    await tester.pumpWidget(_Split(width: 1000, share: 0.3, onShare: (_) {}));
    expect(find.byType(DraggableDivider), paints..rrect());
  });
}

/// A screen of [width] with the divider on it, and the channel's own limits.
class _Split extends StatefulWidget {
  const _Split({
    required this.width,
    required this.share,
    required this.onShare,
    this.chatOnLeft = true,
    this.showHandle = true,
    this.onStart,
    this.onEnd,
  });

  final double width;
  final double share;
  final bool chatOnLeft;
  final bool showHandle;
  final ValueChanged<double> onShare;
  final VoidCallback? onStart;
  final VoidCallback? onEnd;

  @override
  State<_Split> createState() => _SplitState();
}

class _SplitState extends State<_Split> {
  late double _share = widget.share;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: OverflowBox(
      maxWidth: widget.width,
      child: SizedBox(
        width: widget.width,
        child: Stack(
          alignment: Alignment.center,
          children: [
            DraggableDivider(
              currentWidth: _share,
              maxWidth: 0.6,
              isResizableOnLeft: widget.chatOnLeft,
              showHandle: widget.showHandle,
              onDragStart: widget.onStart,
              onDragEnd: widget.onEnd,
              onDrag: (share) {
                widget.onShare(share);
                setState(() => _share = share);
              },
            ),
          ],
        ),
      ),
    ),
  );
}

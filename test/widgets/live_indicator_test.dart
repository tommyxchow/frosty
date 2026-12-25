import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/widgets/live_indicator.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget app({double size = 8}) => MaterialApp(
    home: Center(child: LiveIndicator(size: size)),
  );

  testWidgets('the live dot keeps moving', (tester) async {
    await tester.pumpWidget(app());
    expect(find.byType(LiveIndicator), paints..circle());
    await tester.pump(const Duration(minutes: 1));
    expect(tester.hasRunningAnimations, isTrue);
  });

  for (final away in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    testWidgets(
      'it rests while the app is ${away.name} and moves again after',
      (tester) async {
        await tester.pumpWidget(app());
        expect(tester.hasRunningAnimations, isTrue);

        tester.binding.handleAppLifecycleStateChanged(away);
        await tester.pump();
        expect(tester.hasRunningAnimations, isFalse);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(tester.hasRunningAnimations, isTrue);
      },
    );
  }

  testWidgets('a dot that changes size keeps moving', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpWidget(app(size: 12));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.hasRunningAnimations, isTrue);
  });
}

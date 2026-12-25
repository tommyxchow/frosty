import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/widgets/frosty_notification.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

/// Shows a notice for as long as there is one, the way a channel does.
class _Notices extends StatefulWidget {
  const _Notices();

  @override
  State<_Notices> createState() => _NoticesState();
}

class _NoticesState extends State<_Notices> {
  String? notice = 'You were timed out';
  int dismissed = 0;

  void show(String next) => setState(() => notice = next);

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        if (notice != null)
          FrostyNotification(
            message: notice!,
            onDismissed: () => setState(() {
              dismissed++;
              notice = null;
            }),
          ),
      ],
    ),
  );
}

void main() {
  testWidgets('a notice goes away when its X is tapped', (tester) async {
    await withApp(tester, (app) async {
      await app.show(const _Notices());
      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pumpAndSettle();
      expect(find.text('You were timed out'), findsNothing);
    });
  });

  testWidgets('a notice goes away when swiped up, and the next one shows', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await app.show(const _Notices());
      final notices = tester.state<_NoticesState>(find.byType(_Notices));

      await tester.fling(
        find.text('You were timed out'),
        const Offset(0, -200),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.text('You were timed out'), findsNothing);
      expect(notices.dismissed, 1);

      notices.show('You were timed out');
      await tester.pumpAndSettle();
      expect(find.text('You were timed out'), findsOneWidget);
    });
  });

  for (final (way, offset) in const [
    ('down', Offset(0, 200)),
    ('sideways', Offset(300, 0)),
  ]) {
    testWidgets('a notice stays when swiped $way', (tester) async {
      await withApp(tester, (app) async {
        await app.show(const _Notices());
        await tester.fling(find.text('You were timed out'), offset, 1000);
        await tester.pumpAndSettle();
        expect(find.text('You were timed out'), findsOneWidget);
      });
    });
  }

  testWidgets('a notice that cannot be dismissed has no X and ignores swipes', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await app.show(
        const Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: FrostyNotification(message: 'Reconnecting'),
          ),
        ),
      );
      expect(find.byTooltip('Dismiss'), findsNothing);
      await tester.fling(
        find.text('Reconnecting'),
        const Offset(0, -200),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.text('Reconnecting').hitTestable(), findsOneWidget);
    });
  });

  testWidgets('a long notice in large text leaves room for its X', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await app.show(const _Notices(), textScale: 2, rightToLeft: true);
      final notices = tester.state<_NoticesState>(find.byType(_Notices));
      notices.show('A tree needs water, light and time. ' * 20);
      await tester.pumpAndSettle();
      // It is cut short rather than covering the video.
      expect(
        tester.getSize(find.byType(FrostyNotification)).height,
        lessThan(phonePortrait.height / 4),
      );
      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pumpAndSettle();
      expect(find.byType(FrostyNotification), findsNothing);
    });
  });
}

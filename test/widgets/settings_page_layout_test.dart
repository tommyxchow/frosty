import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/settings/widgets/settings_tile_route.dart';
import 'package:frosty/widgets/settings_page_layout.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  const homeBar = 34.0;

  for (final size in [phonePortrait, phoneLandscape]) {
    testWidgets('the last row of a long page scrolls clear of the home bar, '
        '${size == phonePortrait ? 'upright' : 'sideways'}', (tester) async {
      await withApp(tester, (app) async {
        tester.view.padding = const FakeViewPadding(bottom: homeBar);
        await app.show(
          Scaffold(
            body: SettingsPageLayout(
              children: [
                for (var i = 1; i <= 30; i++) ListTile(title: Text('Row $i')),
              ],
            ),
          ),
          size: size,
        );
        await tester.scrollUntilVisible(find.text('Row 30'), 300);
        await tester.fling(find.byType(ListView), const Offset(0, -500), 5000);
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.widgetWithText(ListTile, 'Row 30')).bottom,
          lessThanOrEqualTo(size.height - homeBar),
        );
      });
    });
  }

  // The title bar floats over the page, so the page has to leave room for it.
  for (final (size, cutout) in [(phonePortrait, 59.0), (phoneLandscape, 0.0)]) {
    testWidgets('the first row of a page starts below its title, '
        '${size == phonePortrait ? 'upright' : 'sideways'}', (tester) async {
      await withApp(tester, (app) async {
        tester.view.padding = FakeViewPadding(top: cutout);
        await app.show(
          const Scaffold(
            body: SafeArea(
              child: SettingsTileRoute(
                leading: Icon(Icons.park),
                title: 'Garden',
                child: SettingsPageLayout(
                  children: [ListTile(title: Text('Row 1'))],
                ),
              ),
            ),
          ),
          size: size,
        );
        await tester.tap(find.text('Garden'));
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.widgetWithText(ListTile, 'Row 1')).top,
          greaterThanOrEqualTo(tester.getRect(find.byType(AppBar)).bottom),
        );
      });
    });
  }

  testWidgets(
    'pulling down refreshes a page that can, until the work is done',
    (tester) async {
      await withApp(tester, (app) async {
        final work = Completer<void>();
        var refreshes = 0;
        await app.show(
          Scaffold(
            body: SettingsPageLayout(
              onRefresh: () {
                refreshes++;
                return work.future;
              },
              children: [
                for (var i = 1; i <= 30; i++) ListTile(title: Text('Row $i')),
              ],
            ),
          ),
        );
        await tester.fling(find.text('Row 1'), const Offset(0, 400), 1000);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(refreshes, 1);
        expect(find.byType(RefreshProgressIndicator), findsOneWidget);

        work.complete();
        await tester.pumpAndSettle();
        expect(find.byType(RefreshProgressIndicator), findsNothing);
        expect(refreshes, 1);
      });
    },
  );

  // Bug: a short page should refresh too. Someone with two blocked users can't
  // pull that list to update it.
  testWidgets('a page whose rows all fit cannot be pulled to refresh', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      var refreshes = 0;
      await app.show(
        Scaffold(
          body: SettingsPageLayout(
            onRefresh: () async => refreshes++,
            children: const [ListTile(title: Text('Rowan'))],
          ),
        ),
      );
      await tester.fling(find.text('Rowan'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(refreshes, 0);
    });
  });
}

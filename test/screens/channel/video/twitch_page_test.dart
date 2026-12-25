import 'package:flutter_test/flutter_test.dart';

import '../../../support/cases.dart';
import '../../../support/records.dart';
import '../../../support/test_app.dart';
import 'twitch_page.dart';
import 'web_player.dart';

/// The scripts the app sends, run for real on a made-up Twitch page.
void main() {
  late TwitchPages pages;
  setUpAll(() async => pages = await TwitchPages.start());
  tearDownAll(() => pages.stop());

  Future<void> runPageCase(WidgetTester tester, Case c) async {
    final given = c.given as Json;
    await withApp(tester, settings: given['settings'] as Json? ?? const {}, (
      app,
    ) async {
      final player = await WebPlayer.open(
        app,
        phone: given['phone'] as String?,
      );
      final page = await TwitchPage.open(
        pages,
        player,
        given: given['page'] as Json? ?? const {},
      );
      for (final step in c.when) {
        await page.step(step as Json);
      }
      page.check(c.then as Json);
      expect(page.uncaught, isEmpty);
    });
  }

  runWidgetCases('player-web/page-start', runPageCase);
  runWidgetCases('player-web/page-controls', runPageCase);
  runWidgetCases('player-web/page-quality', runPageCase);
  runWidgetCases('player-web/page-latency', runPageCase);
}

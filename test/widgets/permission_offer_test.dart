import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/utils/twitch_oauth_scopes.dart';
import 'package:frosty/widgets/permission_offer.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

void main() {
  for (final (width, textScale) in [
    (113.0, 1.0), // The narrowest chat beside a video, on a small phone.
    (133.0, 1.3),
    (320.0, 1.0),
    (320.0, 3.0),
  ]) {
    testWidgets('the line fits $width wide with text ${textScale}x as large', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        await app.signIn(old: true);
        await app.show(
          Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: const PermissionOffer(
                  feature: TwitchFeature.everyEmote,
                  message: 'Log in again to see all your emotes.',
                ),
              ),
            ),
          ),
          textScale: textScale,
        );
        await tester.pumpAndSettle();
        expect(find.text('Log in').hitTestable(), findsOneWidget);

        final close = find.byTooltip("Don't show this again");
        expect(tester.getRect(close).right, lessThanOrEqualTo(width));
        await tester.tap(close);
        await tester.pumpAndSettle();
        expect(find.text('Log in'), findsNothing);
      });
    });
  }
}

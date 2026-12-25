import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/widgets/frosty_cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';
import 'fake_images.dart';

Widget _image(
  String url, {
  String? cacheKey,
  bool keepOld = false,
  bool retries = false,
}) => Scaffold(
  body: FrostyCachedNetworkImage(
    imageUrl: url,
    cacheKey: cacheKey,
    useOldImageOnUrlChange: keepOld,
    retriesOnUpdate: retries,
    placeholder: (context, url) => const Text('Loading'),
  ),
);

void main() {
  testWidgets('an image shows its placeholder until it is downloaded', (
    tester,
  ) async {
    await withImages(tester, (app, images) async {
      await app.show(_image('https://example.com/oak.png'));
      await tester.pump();
      expect(find.text('Loading'), findsOneWidget);
      expect(FakeImages.shown, findsNothing);

      await images.waitFor(1);
      await tester.pumpAndSettle();
      expect(find.text('Loading'), findsNothing);
    });
  });

  testWidgets('an image saved under a name is found again by that name, even '
      'at another address', (tester) async {
    await withImages(tester, (app, images) async {
      await images.alreadyShown(
        'https://example.com/elm-small.png',
        cacheKey: 'elm',
      );
      await app.show(
        _image('https://example.com/elm-large.png', cacheKey: 'elm'),
      );
      await images.waitFor(1);
      expect(images.downloads, isEmpty);
    });
  });

  testWidgets('an image that failed is downloaded again at the next refresh', (
    tester,
  ) async {
    await withImages(tester, (app, images) async {
      const url = 'https://example.com/ash.png';
      images.failing = true;
      await app.show(_image(url, cacheKey: 'ash', retries: true));
      await tester.pumpUntil(
        () => images.downloads.isNotEmpty && imageCache.pendingImageCount == 0,
        waitingFor: 'the download to fail',
      );
      expect(FakeImages.shown, findsNothing);

      images.failing = false;
      await app.show(_image(url, cacheKey: 'ash', retries: true));
      await images.waitFor(1);
      expect(images.downloads, [url, url]);

      // One that loaded isn't asked for again.
      await app.show(_image(url, cacheKey: 'ash', retries: true));
      await tester.pumpAndSettle();
      expect(images.downloads, hasLength(2));
    });
  });

  for (final keepOld in [true, false]) {
    testWidgets(
      keepOld
          ? 'a refreshed image keeps the old one up while it downloads'
          : 'a different image goes back to the placeholder while it downloads',
      (tester) async {
        await withImages(tester, (app, images) async {
          await app.show(
            _image('https://example.com/fir-$keepOld-1.png', keepOld: keepOld),
          );
          await images.waitFor(1);
          await tester.pumpAndSettle();

          await app.show(
            _image('https://example.com/fir-$keepOld-2.png', keepOld: keepOld),
          );
          // Past any fade, but before the download, which needs a real wait.
          await tester.pump();
          await tester.pump(const Duration(seconds: 2));
          expect(images.downloads, hasLength(1));
          expect(FakeImages.shown, keepOld ? findsOneWidget : findsNothing);
        });
      },
    );
  }
}

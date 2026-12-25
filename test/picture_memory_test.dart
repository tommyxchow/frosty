import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens/settings/stores/fake_twitch.dart';
import 'support/test_app.dart';
import 'whole_app.dart';

void main() {
  testWidgets('of 1,000 pictures seen, the last 250 stay in memory', (
    tester,
  ) async {
    final cache = PaintingBinding.instance.imageCache;
    final before = cache.maximumSize;
    addTearDown(() => cache.maximumSize = before);

    await withApp(tester, startUp: false, (app) async {
      await startWholeApp(tester, app, FakeTwitch(app.http));

      final picture = await tester.runAsync(
        () => createTestImage(width: 28, height: 28, cache: false),
      );
      cache.clear();
      await tester.runAsync(() async {
        for (var i = 0; i < 1000; i++) {
          await _show(cache, 'emote $i', picture!);
        }
      });

      expect(cache.currentSize, 250);
      expect(cache.containsKey('emote 999'), isTrue);
      expect(cache.containsKey('emote 749'), isFalse);
      cache.clear();
      picture!.dispose();
    });
  });
}

/// Loads a picture, and takes it off the screen again.
Future<void> _show(ImageCache cache, String name, ui.Image picture) async {
  final listener = ImageStreamListener((image, _) => image.dispose());
  cache.putIfAbsent(
      name,
      () => OneFrameImageStreamCompleter(
        Future.value(ImageInfo(image: picture.clone())),
      ),
    )!
    ..addListener(listener)
    ..removeListener(listener);
  await Future<void>.delayed(Duration.zero);
}

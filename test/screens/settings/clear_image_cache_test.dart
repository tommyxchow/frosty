import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/cache_manager.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
// The image cache's database, which a phone sets up when the app starts.
// ignore: depend_on_referenced_packages
import 'package:sqflite/sqflite.dart';

import '../../support/fake_phone.dart';
import '../../support/test_app.dart';
import 'settings_pages.dart';

void main() {
  // The cache opens once and keeps what it opened with, so open it before any
  // test starts its own clock.
  setUpAll(() async {
    databaseFactory = databaseFactorySqflitePlugin;
    fakeImageCache();
    await CustomCacheManager.instance.emptyCache();
  });

  /// Saves two images: one the cache knows about, and one it lost track of.
  Future<List<File>> saveImages(WidgetTester tester) async {
    final folder = await tester.pumpThrough(getTemporaryDirectory());
    final images = [
      for (final name in ['known.png', 'forgotten.png'])
        File('${folder.path}/${CustomCacheManager.key}/$name'),
    ];
    await tester.runAsync(() async {
      for (final image in images) {
        await image.create(recursive: true);
      }
    });
    answerChannel(
      const MethodChannel('com.tekartik.sqflite'),
      (call) => switch (call.method) {
        'getDatabasesPath' => folder.path,
        'openDatabase' => {'id': 1},
        'query' => {
          'columns': [
            '_id',
            'url',
            'key',
            'relativePath',
            'validTill',
            'touched',
            'length',
          ],
          'rows': [
            [1, 'https://example.com/a.png', 'a', 'known.png', 0, 0, 0],
          ],
        },
        'insert' || 'update' => 1,
        _ => null,
      },
    );
    return images;
  }

  testWidgets('clearing the image cache deletes every saved image, then says '
      'so', (tester) async {
    await withApp(tester, (app) async {
      final images = await saveImages(tester);
      await openPage(app, 'Settings');

      await tester.tap(find.text('Clear image cache'));
      expect(find.text('Image cache cleared'), findsNothing);
      await tester.pumpUntil(
        () => find.text('Image cache cleared').evaluate().isNotEmpty,
        waitingFor: 'the cache to be cleared',
      );
      expect([for (final image in images) image.existsSync()], [false, false]);
      expect(app.phone.system.haptics, ['lightImpact']);
    });
  });

  testWidgets('leaving the settings while the cache is cleared is fine', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final images = await saveImages(tester);
      await openPage(app, 'Settings');
      await tester.tap(find.text('Clear image cache'));
      await app.show(const Text('Home'));
      await tester.pumpUntil(
        () => images.every((image) => !image.existsSync()),
        waitingFor: 'the images to be deleted',
      );
      await tester.pumpThrough(CustomCacheManager.removeOrphanedCacheFiles());
      expect(find.text('Home'), findsOneWidget);
    });
  });
}

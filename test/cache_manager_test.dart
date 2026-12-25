// The app takes file names apart at each "/", which is right on a phone.
@TestOn('!windows')
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/cache_manager.dart';
import 'package:path_provider/path_provider.dart';
// Comes with the picture cache. A phone sets this up when the app starts.
// ignore: depend_on_referenced_packages
import 'package:sqflite/sqflite.dart';

import 'support/cases.dart';
import 'support/fake_phone.dart';
import 'support/records.dart';

void main() {
  databaseFactory = databaseFactorySqflitePlugin;

  runCases('api/image_cache', (c) async {
    final Json given = c.given;
    _fakeDatabase(
      remembered: [...given['remembered'] as List],
      isBroken: given['memoryIsBroken'] == true,
    );
    final phone = await getTemporaryDirectory();
    final cache = Directory('${phone.path}/libCachedImageData');
    for (final file in given['files'] as List? ?? const []) {
      File('${cache.path}/$file')
        ..createSync(recursive: true)
        ..writeAsStringSync('FAKE-PICTURE');
    }

    final cleaning = CustomCacheManager.removeOrphanedCacheFiles();
    final then = c.then as Json;
    if (then['fails'] == true) {
      await expectLater(cleaning, throwsA(isA<Exception>()));
    } else {
      await cleaning;
    }

    expect(
      cache.existsSync()
          ? [
              for (final file in cache.listSync(recursive: true))
                if (file is File) file.path.substring(cache.path.length + 1),
            ]
          : null,
      then['left'] == null ? isNull : unorderedEquals(then['left'] as List),
    );
  });

  runCases('api/image_cache_limits', (c) async {
    _fakeDatabase();
    final limits = CustomCacheManager.instance.config;
    expect({
      'days': limits.stalePeriod.inDays,
      'pictures': limits.maxNrOfCacheObjects,
    }, c.then);
    // Reading the limits opens the database, so wait for that to end.
    await CustomCacheManager.instance.store.emptyCache();
  });
}

/// The app's list of the pictures it saved.
void _fakeDatabase({
  List<String> remembered = const [],
  bool isBroken = false,
}) {
  fakeImageCache();
  answerChannel(const MethodChannel('com.tekartik.sqflite'), (call) {
    switch (call.method) {
      case 'openDatabase':
        return {'id': 1};
      case 'getDatabasesPath':
        return Directory.systemTemp.path;
      case 'query' when !'${call.arguments}'.contains('cacheObject'):
        // The database asks for its own version while it opens. That has to
        // work, since one failed open breaks the cache until a restart.
        return {
          'columns': ['user_version'],
          'rows': [
            [3],
          ],
        };
      case 'query':
        if (isBroken) {
          throw PlatformException(code: 'FAKE-DATABASE-FAILURE');
        }
        return {
          'columns': '_id url key relativePath validTill touched'.split(' '),
          'rows': [
            for (final (index, file) in remembered.indexed)
              [index, 'https://example.com/$file', file, file, 0, 0],
          ],
        };
    }
    return null;
  });
}

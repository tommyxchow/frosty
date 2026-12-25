// The app takes file names apart at each "/", which is right on a phone.
@TestOn('!windows')
library;

import 'dart:async';
import 'dart:convert';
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

  // This one goes first, since the list stays open once it opened.
  test('pictures load again after their list failed to open', () async {
    var opens = false;
    _fakeDatabase(opens: () => opens);
    final phone = await getTemporaryDirectory();
    final cache = Directory('${phone.path}/libCachedImageData')
      ..createSync(recursive: true);

    // The clean-up at the start and the first picture wait for the same list.
    await Future.wait([
      for (final waiting in [
        CustomCacheManager.removeOrphanedCacheFiles(),
        _savePicture(),
      ])
        expectLater(waiting, throwsA(isA<Exception>())),
    ]);

    opens = true;
    await _savePicture();
    cache.deleteSync(recursive: true);
  }, timeout: const Timeout(Duration(seconds: 10)));

  test('saved pictures are never listed all at once', () async {
    _fakeDatabase();
    final phone = await getTemporaryDirectory();
    final cache = Directory('${phone.path}/libCachedImageData')
      ..createSync(recursive: true);
    File('${cache.path}/forgotten.webp').createSync();

    await IOOverrides.runZoned(
      CustomCacheManager.removeOrphanedCacheFiles,
      createDirectory: (path) => path == cache.path
          ? _SlowToList(cache)
          : Zone.root.run(() => Directory(path)),
    );
    expect(cache.listSync(), isEmpty);
  });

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

/// A folder with so many files that listing them in one go, with [listSync],
/// would hold up the app.
class _SlowToList extends Fake implements Directory {
  _SlowToList(this._folder);

  final Directory _folder;

  @override
  String get path => _folder.path;

  @override
  Future<bool> exists() => _folder.exists();

  @override
  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) => _folder.list(recursive: recursive, followLinks: followLinks);
}

/// What showing a new picture ends with.
Future<void> _savePicture() => CustomCacheManager.instance.putFile(
  'https://example.com/a.webp',
  utf8.encode('FAKE-PICTURE'),
);

/// The app's list of the pictures it saved. It fails to open while [opens] says
/// so.
void _fakeDatabase({
  List<String> remembered = const [],
  bool isBroken = false,
  bool Function()? opens,
}) {
  fakeImageCache();
  answerChannel(const MethodChannel('com.tekartik.sqflite'), (call) async {
    switch (call.method) {
      case 'openDatabase':
        if (opens?.call() == false) {
          // Long enough for both to be waiting.
          await Future<void>.delayed(const Duration(milliseconds: 50));
          throw PlatformException(code: 'FAKE-DATABASE-FAILURE');
        }
        return {'id': 1};
      case 'insert':
        return 1;
      case 'getDatabasesPath':
        return Directory.systemTemp.path;
      case 'query' when !'${call.arguments}'.contains('cacheObject'):
        // The database asks for its own version while it opens.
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

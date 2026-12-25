import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path_provider/path_provider.dart';

class CustomCacheManager {
  static const key = 'libCachedImageData';

  static _SavedPictures _repo = _SavedPictures(databaseName: key);
  static CacheManager? _instance;

  static CacheManager get instance => _instance ??= CacheManager(
    Config(
      key,
      stalePeriod: const Duration(days: 30),
      maxNrOfCacheObjects: 10000,
      repo: _repo,
    ),
  );

  static Future<void> removeOrphanedCacheFiles() async {
    final tempDir = await getTemporaryDirectory();
    final cacheDir = Directory('${tempDir.path}/$key');

    if (!await cacheDir.exists()) {
      return;
    }

    // A few at a time, since listing thousands at once holds up the first page.
    final allFiles = await cacheDir.list(recursive: true).toList();

    final repo = _repo;
    await repo.open();
    final cachedObjects = await repo.getAllObjects();
    final dbFiles = cachedObjects.map((e) => e.relativePath).toSet();

    final orphanedFiles = allFiles.where((file) {
      final relativePath = file.path.split('$key/').last;
      return !dbFiles.contains(relativePath);
    }).toList();

    final deletions = orphanedFiles.map((file) => file.delete()).toList();

    try {
      await Future.wait(deletions);
      // ignore: empty_catches
    } catch (e) {}
  }
}

/// The list of saved pictures.
///
/// The package never opens it again after one failed try, and leaves everyone
/// else who asked for it waiting. So a failure is passed on to them here, and
/// the next picture starts over with a new list.
class _SavedPictures extends CacheObjectProvider {
  _SavedPictures({super.databaseName});

  @override
  Future<bool> open() async {
    try {
      return await super.open();
    } catch (error, stackTrace) {
      final waiting = openCompleter;
      if (waiting != null && !waiting.isCompleted) {
        CustomCacheManager._repo = _SavedPictures(databaseName: databaseName);
        CustomCacheManager._instance = null;
        waiting.future.ignore();
        waiting.completeError(error, stackTrace);
      }
      rethrow;
    }
  }
}

/// A server that has every image, for screens that show downloaded ones.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/cache_manager.dart';
import 'package:material_ui/material_ui.dart';
// A phone starts this plugin by itself, a computer doesn't.
// ignore: depend_on_referenced_packages
import 'package:sqflite/sqflite.dart'
    show databaseFactory, databaseFactoryOrNull, databaseFactorySqflitePlugin;

import '../support/test_app.dart';

/// Runs [body] in an app that can download images, each [size] large.
///
/// Downloads are real, so wait for one with [FakeImages.waitFor].
Future<void> withImages(
  WidgetTester tester,
  Future<void> Function(TestApp app, FakeImages images) body, {
  Size size = const Size(320, 180),
}) => withApp(tester, (app) async {
  final images = await _start(tester, size);
  // A download cut off by the end of a test would block the next test's.
  try {
    await body(app, images);
    await images._finish();
  } catch (_) {
    try {
      await images._finish();
    } catch (_) {
      // The first failure is the one worth reading.
    }
    rethrow;
  }
});

Future<FakeImages> _start(WidgetTester tester, Size size) async {
  final images = await tester.runAsync(() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final images = FakeImages._(tester, server, await _png(size));
    _current = images;
    await _startCache();
    return images;
  });
  imageCache
    ..clear()
    ..clearLiveImages();
  return images!;
}

FakeImages? _current;
var _connected = false;

/// The app makes one image cache with one HTTP client and keeps both, so they
/// have to be made while this points them here. On the real clock too, since one
/// started inside a test would stop working when that test ends.
Future<void> _startCache() async {
  if (_connected) return;
  _connected = true;
  if (databaseFactoryOrNull == null) {
    databaseFactory = databaseFactorySqflitePlugin;
  }
  final others = HttpOverrides.current;
  HttpOverrides.global = _ToFakeImages();
  final cache = CustomCacheManager.instance;
  HttpOverrides.global = others;
  // The first look-up plans a cleanup of old files, and no other is planned
  // until it has run. Left at ten seconds it would run in the middle of a test.
  cache.store.cleanupRunMinInterval = const Duration(days: 1);
  await cache.getFileFromCache('nothing');
}

class _ToFakeImages extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..findProxy = ((_) => 'DIRECT')
        ..connectionFactory = (_, _, _) => Socket.startConnect(
          InternetAddress.loopbackIPv4,
          _current!._server.port,
        );
}

Future<Uint8List> _png(Size size) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(Offset.zero & size, Paint()..color = Colors.green);
  final image = await recorder.endRecording().toImage(
    size.width.toInt(),
    size.height.toInt(),
  );
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

class FakeImages {
  FakeImages._(this._tester, this._server, this._bytes) {
    _server.listen((request) {
      downloads.add('https://${request.headers.host}${request.uri}');
      request.response
        ..statusCode = failing ? HttpStatus.internalServerError : HttpStatus.ok
        ..persistentConnection = false
        ..headers.contentType = ContentType('image', 'png')
        ..add(failing ? const [] : _bytes);
      unawaited(request.response.close());
    });
  }

  final WidgetTester _tester;
  final HttpServer _server;
  Uint8List _bytes;

  /// From now on, every image is red and blue in turn, each for a tenth of a
  /// second.
  void startMoving() => _bytes = base64Decode(
    'R0lGODlhAQABAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACgAAACwA'
    'AAAAAQABAAAIBAABBAQAIfkEAQoAAQAsAAAAAAEAAQCBAAD/AAAAAAAAAAAACAQAAQQEADs=',
  );

  /// While true, every download fails.
  bool failing = false;

  /// The address of every image the app downloaded, in order.
  final downloads = <String>[];

  /// Saves the image at [url] on the phone under [cacheKey], the way showing it
  /// once does.
  Future<void> alreadyShown(String url, {String? cacheKey}) => _tester.runAsync(
    () => CustomCacheManager.instance.putFile(url, _bytes, key: cacheKey),
  );

  /// Waits until [count] images show.
  Future<void> waitFor(int count) => _tester.pumpUntil(
    () => shown.evaluate().length == count,
    waitingFor: '$count images to show',
  );

  Future<void> _finish() => _tester.pumpUntil(
    () => imageCache.pendingImageCount == 0,
    waitingFor: 'the downloads to finish',
  );

  /// Images that have finished loading, unlike their placeholders.
  static final shown = find.byWidgetPredicate(
    (widget) => widget is RawImage && widget.image != null,
  );
}

import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/widgets/frosty_photo_view_dialog.dart';
import 'package:material_ui/material_ui.dart';

import '../support/cases.dart';
import '../support/test_app.dart';
import 'fake_images.dart';

const _emoteUrl = 'https://example.com/treeWave.webp';
const _streamUrl = 'https://example.com/1001-{width}x{height}.jpg';

/// Opens a photo over a page that says "Open", and waits until it shows.
Future<void> _open(
  WidgetTester tester,
  TestApp app,
  FakeImages images, {
  String url = _emoteUrl,
  String? cacheKey,
  Size size = phonePortrait,
}) async {
  await _show(tester, app, url, cacheKey: cacheKey, size: size);
  await images.waitFor(1);
  await tester.pumpAndSettle();
}

/// The same, without waiting for the download.
Future<void> _show(
  WidgetTester tester,
  TestApp app,
  String url, {
  String? cacheKey,
  Size size = phonePortrait,
}) async {
  await app.show(
    Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showDialog(
            context: context,
            builder: (_) =>
                FrostyPhotoViewDialog(imageUrl: url, cacheKey: cacheKey),
          ),
          child: const Text('Open'),
        ),
      ),
    ),
    size: size,
  );
  await tester.tap(find.text('Open'));
  await tester.pump();
}

final _photo = find.byType(FrostyPhotoViewDialog);

Offset _center(WidgetTester tester) => tester.getCenter(FakeImages.shown);

/// Drags up or down [by] and lets go at [speed] a second. Down is positive.
Future<void> _drag(WidgetTester tester, double by, {double speed = 0}) async {
  final direction = (by == 0 ? speed : by).sign;
  final finger = await tester.startGesture(_center(tester));
  // Far enough for the app to see a drag. It doesn't count as distance.
  await finger.moveBy(
    Offset(0, 20 * direction),
    timeStamp: const Duration(milliseconds: 10),
  );
  // The speed is measured over the last tenth of a second.
  await finger.moveBy(
    Offset(0, by - speed / 10),
    timeStamp: const Duration(milliseconds: 20),
  );
  for (var i = 1; i <= 10; i++) {
    await finger.moveBy(
      Offset(0, speed / 100),
      timeStamp: Duration(milliseconds: 500 + i * 10),
    );
  }
  await finger.up(timeStamp: const Duration(milliseconds: 610));
  await tester.pump();
}

Future<void> _doubleTap(WidgetTester tester) async {
  await tester.tapAt(_center(tester));
  await tester.pump(const Duration(milliseconds: 60));
  await tester.tapAt(_center(tester));
  await tester.pumpAndSettle();
}

void main() {
  runWidgetCases('settings/photo_drag', (tester, c) async {
    await withImages(tester, (app, images) async {
      final height = (c.given['screenHeight'] as num).toDouble();
      await _open(tester, app, images, size: Size(400, height));
      final start = _center(tester);

      await _drag(
        tester,
        (c.given['dragged'] as num).toDouble(),
        speed: (c.given['speed'] as num).toDouble(),
      );
      final released = _center(tester);
      await tester.pump(const Duration(milliseconds: 100));
      final moved = _center(tester).dy - released.dy;
      await tester.pumpAndSettle();

      if (c.then['closes'] as bool) {
        expect(moved > 0 ? 'down' : 'up', c.then['leaves']);
        expect(_photo, findsNothing);
        expect(find.text('Open'), findsOneWidget);
      } else {
        expect(_photo, findsOneWidget);
        expect(_center(tester), start);
      }
    });
  });

  testWidgets('the X closes the photo', (tester) async {
    await withImages(tester, (app, images) async {
      await _open(tester, app, images);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(_photo, findsNothing);
      expect(find.text('Open'), findsOneWidget);
    });
  });

  testWidgets('a photo that is springing back can be caught and dragged away', (
    tester,
  ) async {
    await withImages(tester, (app, images) async {
      await _open(tester, app, images);
      final start = _center(tester).dy;
      await _drag(tester, 150);
      await tester.pump(const Duration(milliseconds: 50));
      final caught = _center(tester).dy;
      expect(caught, greaterThan(start));

      final finger = await tester.startGesture(_center(tester));
      await finger.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(seconds: 1));
      expect(_center(tester).dy, caught);
      await finger.moveBy(const Offset(0, 169));
      await finger.up();
      await tester.pumpAndSettle();
      expect(_photo, findsNothing);
    });
  });

  testWidgets('a double tap zooms in, and then a drag no longer closes it', (
    tester,
  ) async {
    await withImages(tester, (app, images) async {
      await _open(tester, app, images);
      final fitted = tester.getRect(FakeImages.shown).width;
      await _doubleTap(tester);
      expect(tester.getRect(FakeImages.shown).width, greaterThan(fitted));

      await _drag(tester, 400, speed: 2000);
      await tester.pumpAndSettle();
      expect(_photo, findsOneWidget);
    });
  });

  testWidgets('two fingers zoom in, and then a drag no longer closes it', (
    tester,
  ) async {
    await withImages(tester, (app, images) async {
      await _open(tester, app, images);
      final fitted = tester.getRect(FakeImages.shown).width;
      final center = _center(tester);
      final left = await tester.startGesture(center - const Offset(40, 0));
      final right = await tester.startGesture(center + const Offset(40, 0));
      for (var i = 0; i < 10; i++) {
        await left.moveBy(const Offset(-10, 0));
        await right.moveBy(const Offset(10, 0));
        await tester.pump();
      }
      await left.up();
      await right.up();
      await tester.pumpAndSettle();
      expect(tester.getRect(FakeImages.shown).width, greaterThan(fitted));

      await _drag(tester, 400, speed: 2000);
      await tester.pumpAndSettle();
      expect(_photo, findsOneWidget);
    });
  });

  testWidgets('a zoomed photo can be moved sideways', (tester) async {
    await withImages(tester, (app, images) async {
      await _open(tester, app, images);
      await _doubleTap(tester);
      final before = _center(tester).dx;
      await tester.timedDragFrom(
        const Offset(200, 400),
        const Offset(-100, 0),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      expect(_center(tester).dx, lessThan(before));
    });
  });

  testWidgets('a zoomed photo can be moved up and down', (tester) async {
    await withImages(tester, (app, images) async {
      await _open(tester, app, images);
      await _doubleTap(tester);
      expect(tester.getRect(FakeImages.shown).top, lessThan(0));
      final before = _center(tester);
      await tester.timedDragFrom(
        const Offset(200, 400),
        const Offset(0, 200),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      expect(_center(tester).dy, greaterThan(before.dy));
    }, size: const Size(100, 1000));
  });

  testWidgets('a stream photo opens at once from the picture on its card, and '
      'the original is downloaded only when asked for', (tester) async {
    await withImages(tester, (app, images) async {
      await images.alreadyShown(
        'https://example.com/1001-130x73.jpg',
        cacheKey: 'card-1001',
      );
      await _open(tester, app, images, url: _streamUrl, cacheKey: 'card-1001');
      expect(images.downloads, isEmpty);

      await tester.tap(find.text('View original'));
      await tester.pump();
      await images.waitFor(1);
      expect(images.downloads, ['https://example.com/1001.jpg']);
      expect(find.text('View original'), findsNothing);

      await tester.tap(find.text('View thumbnail'));
      await tester.pump();
      await images.waitFor(1);
      expect(find.text('View original'), findsOneWidget);
      expect(images.downloads, hasLength(1));
    });
  });

  testWidgets('the original is downloaded again once its card has a new '
      'picture', (tester) async {
    await withImages(tester, (app, images) async {
      await images.alreadyShown('https://example.com/1001.jpg');
      for (final card in ['card-1001-9am', 'card-1001-3pm']) {
        await images.alreadyShown(
          'https://example.com/1001-130x73.jpg',
          cacheKey: card,
        );
        await _open(tester, app, images, url: _streamUrl, cacheKey: card);
        await tester.tap(find.text('View original'));
        await tester.pump();
        await images.waitFor(1);
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
      }
      expect(images.downloads, [
        'https://example.com/1001.jpg',
        'https://example.com/1001.jpg',
      ]);
    });
  });

  testWidgets('an emote has only one size, so there is no original to view', (
    tester,
  ) async {
    await withImages(tester, (app, images) async {
      await _open(tester, app, images);
      expect(images.downloads, [_emoteUrl]);
      expect(find.text('View original'), findsNothing);
    });
  });

  testWidgets('a stream photo whose card never loaded asks for the size the '
      'card would', (tester) async {
    await withImages(tester, (app, images) async {
      await _open(
        tester,
        app,
        images,
        url: 'https://example.com/1002-{width}x{height}.jpg',
        cacheKey: 'card-1002',
      );
      expect(images.downloads, ['https://example.com/1002-130x73.jpg']);
      expect(find.text('View original'), findsOneWidget);
    });
  });

  testWidgets('a photo that cannot be downloaded shows a broken picture and '
      'still closes', (tester) async {
    await withImages(tester, (app, images) async {
      images.failing = true;
      await _show(tester, app, 'https://example.com/missing.webp');
      await tester.pumpUntil(
        () => find.byIcon(Icons.broken_image).evaluate().isNotEmpty,
        waitingFor: 'the download to fail',
      );
      // Only a debug build reports it as an error.
      expect('${tester.takeException()}', contains('Invalid statusCode: 500'));
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(_photo, findsNothing);
    });
  });

  testWidgets('tapping the X right after a flick closes only the photo', (
    tester,
  ) async {
    await withImages(tester, (app, images) async {
      await _open(tester, app, images);
      await _drag(tester, 100, speed: 900);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(_photo, findsNothing);
      expect(find.text('Open'), findsOneWidget);
    });
  });
}

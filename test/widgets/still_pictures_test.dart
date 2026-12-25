import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/irc.dart';
import 'package:frosty/screens/channel/chat/stores/chat_assets_store.dart';
import 'package:material_ui/material_ui.dart';

import '../support/records.dart';
import '../support/test_app.dart';
import 'fake_images.dart';

/// Shows a received message with the Twitch emote [id], which moves.
Future<void> _showEmote(TestApp app, FakeImages images, String id) async {
  images.startMoving();
  final assets = ChatAssetsStore(
    twitchApi: app.twitchApi,
    bttvApi: app.bttvApi,
    ffzApi: app.ffzApi,
    sevenTVApi: app.sevenTVApi,
    globalAssetsStore: app.globalAssets,
  );
  final message = IRCMessage.fromString(
    chatLine('treeWave', tags: {'emotes': '$id:0-7'}),
  );
  await app.show(
    Scaffold(
      body: Builder(
        builder: (context) => Text.rich(
          TextSpan(
            children: message.generateSpan(
              context,
              assetsStore: assets,
              badgeScale: 1,
              emoteScale: 1,
              launchExternal: false,
            ),
          ),
        ),
      ),
    ),
  );
  await images.waitFor(1);
}

/// Whether the picture on screen changes within a second.
Future<bool> _moves(WidgetTester tester) async {
  final frames = <Object>{};
  for (var i = 0; i < 10; i++) {
    // The next frame is read from the file on the real clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    final picture = tester.widget<RawImage>(FakeImages.shown).image!;
    final bytes = await tester.runAsync(picture.toByteData);
    frames.add(bytes!.getUint32(0));
  }
  return frames.length > 1;
}

void main() {
  testWidgets('an emote in a message moves', (tester) async {
    await withImages(tester, (app, images) async {
      await _showEmote(app, images, 'moving1');
      expect(await _moves(tester), isTrue);
    });
  });

  testWidgets('with animated emotes off it shows, and holds still', (
    tester,
  ) async {
    await withImages(tester, (app, images) async {
      app.settings.animateEmotes = false;
      await _showEmote(app, images, 'moving2');
      expect(await _moves(tester), isFalse);
    });
  });

  testWidgets('turning animated emotes off and on reaches what is on screen', (
    tester,
  ) async {
    await withImages(tester, (app, images) async {
      await _showEmote(app, images, 'moving3');
      app.settings.animateEmotes = false;
      await tester.pump();
      expect(await _moves(tester), isFalse);

      app.settings.animateEmotes = true;
      await tester.pump();
      expect(await _moves(tester), isTrue);
    });
  });

  testWidgets('a phone set to remove animations holds emotes still too', (
    tester,
  ) async {
    await withImages(tester, (app, images) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await _showEmote(app, images, 'moving4');
      expect(await _moves(tester), isFalse);
    });
  });

  testWidgets('the whole app goes by the setting, sheets included', (
    tester,
  ) async {
    await withApp(tester, settings: {'animateEmotes': false}, (app) async {
      await app.showWholeApp();
      final navigator = tester.element(find.byType(Navigator));
      expect(MediaQuery.disableAnimationsOf(navigator), isTrue);

      app.settings.animateEmotes = true;
      await tester.pump();
      expect(MediaQuery.disableAnimationsOf(navigator), isFalse);
    });
  });
}

/// The sheet that opens for an emote or a badge in chat.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/emotes.dart';
import 'package:frosty/models/irc.dart';
import 'package:frosty/screens/channel/chat/stores/chat_assets_store.dart';
import 'package:frosty/widgets/frosty_cached_network_image.dart';
import 'package:frosty/widgets/frosty_photo_view_dialog.dart';
import 'package:material_ui/material_ui.dart';

import '../support/cases.dart';
import '../support/records.dart';
import '../support/test_app.dart';

const _picture = 'https://example.com/treeWave.webp';

const _moderatorBadge = {
  'set_id': 'moderator',
  'versions': [
    {
      'id': '1',
      'title': 'Moderator',
      'description': '',
      'image_url_1x': 'https://example.com/1.png',
      'image_url_2x': 'https://example.com/2.png',
      'image_url_4x': 'https://example.com/4.png',
    },
  ],
};

/// Every line of text in the open sheet, top to bottom.
List<String?> _sheetText(WidgetTester tester) => [
  for (final text in tester.widgetList<Text>(
    find.descendant(of: find.byType(ListView), matching: find.byType(Text)),
  ))
    text.data,
];

const _copyName = 'Copy name';
const _copyUrl = 'Copy image link';
const _open = 'Open in browser';

Future<void> _tapRow(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

/// Shows the message in [line], then taps its first picture.
Future<void> _tapPicture(
  TestApp app,
  String line, {
  List<Emote> emotes = const [],
  bool loadBadges = false,
}) async {
  final tester = app.tester;
  if (loadBadges) await tester.pumpThrough(app.globalAssets.ensureLoaded());
  final assets = ChatAssetsStore(
    twitchApi: app.twitchApi,
    bttvApi: app.bttvApi,
    ffzApi: app.ffzApi,
    sevenTVApi: app.sevenTVApi,
    globalAssetsStore: app.globalAssets,
  );
  emotes.forEach(assets.addChannelEmote);
  await app.show(
    Scaffold(
      body: Center(
        child: Builder(
          builder: (context) => Text.rich(
            TextSpan(
              children: IRCMessage.fromString(line).generateSpan(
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
    ),
  );
  await _tapFirstPicture(tester);
}

Future<void> _tapFirstPicture(WidgetTester tester) async {
  await tester.tap(
    find.ancestor(
      of: find.byType(FrostyCachedNetworkImage).first,
      matching: find.byType(InkWell),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  /// Opens the sheet of [emote] the way the emote menu does.
  Future<void> openDetails(
    TestApp app,
    Emote emote, {
    bool inBrowser = false,
  }) async {
    await app.show(
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => IRCMessage.showEmoteDetailsBottomSheet(
              context,
              emote: emote,
              launchExternal: inBrowser,
            ),
            child: const Text('Details'),
          ),
        ),
      ),
    );
    await _tapRow(app.tester, 'Details');
  }

  runWidgetCases('irc/emote-details', (tester, c) async {
    await withApp(tester, (app) async {
      final emote = Emote.fromJson({
        'url': _picture,
        'zeroWidth': false,
        ...c.given['emote'] as Json,
      });
      await openDetails(app, emote);
      expect(_sheetText(tester), [
        c.then['title'],
        ...c.then['about'],
        _copyName,
        _copyUrl,
        _open,
      ]);

      await _tapRow(tester, _copyName);
      expect(app.phone.system.clipboard, c.then['copiedName']);
      expect(find.text(_copyName), findsNothing, reason: 'the sheet closes');
    });
  });

  runWidgetCases('irc/emote-pages', (tester, c) async {
    await withApp(tester, (app) async {
      final picture = c.given['picture'] as String;
      await openDetails(
        app,
        Emote(
          name: 'treeWave',
          url: picture,
          type: EmoteType.values.byName(c.given['kind']),
          zeroWidth: false,
        ),
      );
      await _tapRow(tester, _copyUrl);
      expect(app.phone.system.clipboard, picture);

      await _tapRow(tester, 'Details');
      await _tapRow(tester, _open);
      expect(app.phone.links.opened, [(url: c.then['opens'], inApp: true)]);
    });
  });

  testWidgets('copying the picture address copies it and closes the sheet', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await openDetails(app, emote());
      await _tapRow(tester, _copyUrl);
      expect(app.phone.system.clipboard, _picture);
      expect(find.text(_copyUrl), findsNothing);
    });
  });

  for (final inBrowser in [false, true]) {
    final place = inBrowser ? 'the browser' : 'the app';
    testWidgets('the picture opens in $place when links open there', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        await openDetails(app, emote(), inBrowser: inBrowser);
        await _tapRow(tester, _open);
        expect(app.phone.links.opened, [(url: _picture, inApp: !inBrowser)]);
        expect(find.text(_open), findsNothing);
      });
    });
  }

  testWidgets('tapping the picture in the sheet shows it large', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await openDetails(app, emote());
      await tester.tap(find.byType(FrostyCachedNetworkImage));
      // The large view shows a spinner while the picture loads, so it never
      // settles.
      await tester.pump(kThemeAnimationDuration);
      expect(
        tester
            .widget<FrostyPhotoViewDialog>(find.byType(FrostyPhotoViewDialog))
            .imageUrl,
        _picture,
      );
    });
  });

  testWidgets('tapping an emote in a message opens its details', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await _tapPicture(
        app,
        chatLine('hi treeWave'),
        emotes: [
          const Emote(
            name: 'treeWave',
            url: _picture,
            type: EmoteType.bttvShared,
            zeroWidth: false,
            width: 28,
            height: 28,
          ),
        ],
      );
      expect(_sheetText(tester).take(2), [
        'treeWave',
        'BetterTTV shared emote',
      ]);
    });
  });

  runWidgetCases('irc/pile-details', (tester, c) async {
    await withApp(tester, (app) async {
      await _tapPicture(
        app,
        chatLine(c.given['message']),
        emotes: [
          for (final each in c.given['emotes'])
            Emote(
              name: each['name'],
              url: each['image'],
              type: EmoteType.values.byName(each['kind']),
              zeroWidth: each['zeroWidth'],
              // Without a size there is nothing to tap until it has loaded.
              width: each['width'],
              height: each['height'],
            ),
        ],
      );
      // An emoji is text too, so it can also be the picture of the sheet.
      final expected = [
        c.then['title'],
        ?c.then['about'],
        _copyName,
        _copyUrl,
        _open,
      ];
      expect(
        _sheetText(tester).reversed.take(expected.length).toList().reversed,
        expected,
      );
      await _tapRow(tester, _copyName);
      expect(app.phone.system.clipboard, c.then['copiedName']);

      await _tapFirstPicture(tester);
      await _tapRow(tester, _copyUrl);
      expect(app.phone.system.clipboard, c.then['copiedImage']);
    });
  });

  testWidgets('tapping a badge names it and has no name to copy', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      app.http.mock.onGet(
        'https://api.twitch.tv/helix/chat/badges/global',
        (server) => server.reply(200, reply([_moderatorBadge])),
      );
      await _tapPicture(
        app,
        chatLine('Hi', tags: {'badges': 'moderator/1'}),
        loadBadges: true,
      );
      expect(_sheetText(tester), [
        'Moderator',
        'Twitch badge',
        _copyUrl,
        _open,
      ]);

      await _tapRow(tester, _copyUrl);
      expect(app.phone.system.clipboard, 'https://example.com/4.png');
    });
  });

  testWidgets('a bot that moderates is named as both', (tester) async {
    await withApp(tester, (app) async {
      app.http.mock
        ..onGet(
          'https://api.twitch.tv/helix/chat/badges/global',
          (server) => server.reply(200, reply([_moderatorBadge])),
        )
        ..onGet(
          'https://api.frankerfacez.com/v1/badges/ids',
          (server) => server.reply(200, {
            'badges': [
              {
                'id': 2,
                'title': 'Bot',
                'color': '#595959',
                'urls': {
                  '1': 'https://example.com/bot-1.png',
                  '2': 'https://example.com/bot-2.png',
                  '4': 'https://example.com/bot-4.png',
                },
              },
            ],
            'users': {
              '2': [1001],
            },
          }),
        );
      await _tapPicture(
        app,
        chatLine('Hi', tags: {'badges': 'moderator/1'}),
        loadBadges: true,
      );
      expect(_sheetText(tester).first, 'Moderator (Bot)');
    });
  });
}

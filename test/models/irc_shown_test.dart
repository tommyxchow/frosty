/// What a chat message becomes on screen, and what tapping its parts does.
library;

import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/badges.dart';
import 'package:frosty/models/emotes.dart';
import 'package:frosty/models/irc.dart';
import 'package:frosty/models/user.dart';
import 'package:frosty/screens/channel/chat/stores/chat_assets_store.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../support/cases.dart';
import '../support/records.dart';
import '../support/test_app.dart';

const _clocks = {
  'off': TimestampType.disabled,
  '12 hours': TimestampType.twelve,
  '24 hours': TimestampType.twentyFour,
};

/// Where a message is drawn, with the emotes and badges the servers gave.
class _Stage {
  _Stage(this.app)
    : assets = ChatAssetsStore(
        twitchApi: app.twitchApi,
        bttvApi: app.bttvApi,
        ffzApi: app.ffzApi,
        sevenTVApi: app.sevenTVApi,
        globalAssetsStore: app.globalAssets,
      );

  final TestApp app;
  final ChatAssetsStore assets;
  List<InlineSpan> spans = [];

  WidgetTester get tester => app.tester;

  void addEmotes(List<dynamic> emotes) {
    for (final emote in emotes.cast<Json>()) {
      assets.addChannelEmote(
        Emote(
          name: emote['name'],
          url: emote['image'],
          zeroWidth: emote['zeroWidth'] ?? false,
          type: EmoteType.sevenTVChannel,
        ),
      );
    }
  }

  /// Answers the badge servers the way the case says, and loads them.
  Future<void> addBadges(Json given) async {
    final twitch = given['twitch'] as Json? ?? const {};
    final ffz = (given['ffz'] as List? ?? const []).cast<Json>();
    final bttv = given['bttv'] as Json?;
    final channel = given['channel'] as Json? ?? const {};

    app.http.mock
      ..onGet(
        'https://api.twitch.tv/helix/chat/badges/global',
        (server) => server.reply(
          200,
          reply([
            for (final MapEntry(:key, :value) in twitch.entries)
              {
                'set_id': key.split('/').first,
                'versions': [
                  {
                    'id': key.split('/').last,
                    'title': value['name'],
                    'description': '',
                    'image_url_1x': '${value['image']}?1',
                    'image_url_2x': '${value['image']}?2',
                    'image_url_4x': value['image'],
                  },
                ],
              },
          ]),
        ),
      )
      ..onGet(
        'https://api.frankerfacez.com/v1/badges/ids',
        (server) => server.reply(200, {
          'badges': [
            for (final (id, badge) in ffz.indexed)
              {
                'id': id,
                'title': badge['name'],
                'color': '#755000',
                'urls': {
                  '1': '${badge['image']}?1',
                  '2': '${badge['image']}?2',
                  '4': badge['image'],
                },
              },
          ],
          'users': {
            for (final (id, badge) in ffz.indexed) '$id': [badge['userId']],
          },
        }),
      )
      ..onGet(
        'https://api.frankerfacez.com/v1/room/id/2002',
        (server) => server.reply(200, {
          'room': {
            'set': 1,
            'mod_urls': channel['moderator'],
            'vip_badge': channel['vip'],
          },
          'sets': {
            '1': {'emoticons': <Json>[]},
          },
        }),
      )
      ..onGet(
        'https://api.betterttv.net/3/cached/badges',
        (server) => server.reply(200, [
          if (bttv != null)
            {
              'providerId': bttv['userId'],
              'badge': {'description': bttv['name'], 'svg': bttv['image']},
            },
        ]),
      );
    await tester.pumpThrough(app.globalAssets.ensureLoaded());
    await tester.pumpThrough(
      assets.assetsFuture(
        channelId: '2002',
        headers: const {},
        onEmoteError: (Object error) => <Emote>[],
        onBadgeError: (Object error) => <String, ChatBadge>{},
      ),
    );
  }

  Future<void> draw(
    IRCMessage message, {
    bool deleted = false,
    bool openLinksInBrowser = false,
    TimestampType clock = TimestampType.disabled,
    bool phoneUses24Hours = false,
    bool showTimesInHistory = false,
    bool preview = false,
    Map<String, UserTwitch>? channels,
    String? openChannel,
    void Function()? onTapSender,
    void Function(String name)? onTapPerson,
    void Function()? onTapDeleted,
  }) => app.show(
    MediaQuery(
      data: MediaQueryData(alwaysUse24HourFormat: phoneUses24Hours),
      child: Scaffold(
        body: Builder(
          builder: (context) {
            spans = message.generateSpan(
              context,
              assetsStore: assets,
              badgeScale: 1,
              emoteScale: 1,
              launchExternal: openLinksInBrowser,
              showMessage: !deleted,
              timestamp: clock,
              showHistoricalTimestamps: showTimesInHistory,
              forceTimestamp: preview,
              channelIdToUserTwitch: channels,
              currentChannelId: openChannel,
              onTapName: onTapSender,
              onTapPingedUser: onTapPerson,
              onTapDeletedMessage: onTapDeleted ?? () {},
            );
            return Text.rich(TextSpan(children: spans));
          },
        ),
      ),
    ),
  );

  /// What a person sees, left to right, as the cases write it.
  List<Json> get pieces => _joinText([
    for (final span in spans)
      switch (span) {
        TextSpan(:final text, recognizer: null) => {'text': text},
        TextSpan(:final text) => {'tappable': text},
        WidgetSpan(:final child) => _pictures(child),
        _ => throw StateError('Unknown piece $span'),
      },
  ]);

  Json _pictures(Widget child) {
    final tips = tester.widgetList<Tooltip>(_inside<Tooltip>(child));
    final images = [
      for (final widget in tester.widgetList(
        find.descendant(
          of: find.byWidget(child),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is CachedNetworkImage ||
                widget is SvgPicture ||
                widget is Text,
          ),
          matchRoot: true,
        ),
      ))
        switch (widget) {
          CachedNetworkImage(:final imageUrl) => {'image': imageUrl},
          SvgPicture(:final SvgNetworkLoader bytesLoader) => {
            'drawing': bytesLoader.url,
          },
          Text(:final data) => {'emoji': data},
          _ => throw StateError('Unknown picture $widget'),
        },
    ];

    if (tips.isNotEmpty) {
      final tip = tips.single.message;
      return images.isEmpty
          ? {'icon': tip}
          : {'channel': tip, ...images.single};
    }
    return images.length == 1
        ? images.single
        : {
            'stack': [for (final image in images) image.values.single],
          };
  }

  Finder _inside<T extends Widget>(Widget child) => find.descendant(
    of: find.byWidget(child),
    matching: find.byType(T),
    matchRoot: true,
  );
}

/// Joins neighbouring text, so a case doesn't depend on how it was cut up.
List<Json> _joinText(List<Json> pieces) {
  final joined = <Json>[];
  for (final piece in pieces) {
    final before = joined.lastOrNull?['text'];
    if (piece['text'] case final String text when before != null) {
      joined.last = {'text': '$before$text'};
    } else {
      joined.add(piece);
    }
  }
  return joined;
}

/// Writes the times of a case the way this machine's time zone shows them.
List<Json> _expected(List<dynamic> pieces) => _joinText([
  for (final piece in pieces.cast<Json>())
    if (piece['time'] case final String time)
      {
        'text': DateFormat(
          piece['clock'] == '24 hours' ? 'HH:mm' : 'h:mm',
        ).format(DateTime.parse(time).toLocal()),
      }
    else
      piece,
]);

void main() {
  runWidgetCases('irc/shown-text', (tester, c) async {
    await withApp(tester, (app) async {
      final stage = _Stage(app)..addEmotes(c.given['emotes']);
      await stage.draw(
        IRCMessage.fromString(c.given['line']),
        deleted: c.given['deleted'] ?? false,
      );
      if (c.then['pieces'] == null) {
        expect(tester.takeException(), isNotNull);
      } else {
        expect(stage.pieces, _expected(c.then['pieces']));
      }
    });
  });

  testWidgets('a /me message is in italics and other messages are not', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final stage = _Stage(app);
      FontStyle? styleOf(String word) => stage.spans
          .whereType<TextSpan>()
          .singleWhere((span) => span.text == word)
          .style
          ?.fontStyle;

      await stage.draw(
        IRCMessage.fromString(chatLine('\x01ACTION waters\x01')),
      );
      expect(styleOf('waters'), FontStyle.italic);

      await stage.draw(IRCMessage.fromString(chatLine('waters')));
      expect(styleOf('waters'), isNot(FontStyle.italic));
    });
  });

  runWidgetCases('irc/shown-badges', (tester, c) async {
    await withApp(tester, (app) async {
      final stage = _Stage(app);
      await stage.addBadges(c.given);
      await stage.draw(
        IRCMessage.fromString(c.given['line']),
        clock: _clocks[c.given['clock'] ?? 'off']!,
      );
      expect(stage.pieces, _expected(c.then['pieces']));
    });
  });

  runWidgetCases('irc/shown-time', (tester, c) async {
    await withApp(tester, (app) async {
      final stage = _Stage(app);
      await stage.draw(
        IRCMessage.fromString(c.given['line']),
        clock: _clocks[c.given['clock']]!,
        phoneUses24Hours: c.given['phoneUses24Hours'],
        showTimesInHistory: c.given['showTimesInHistory'],
        preview: c.given['preview'],
      );
      expect(stage.pieces, _expected(c.then['pieces']));
    });
  });

  testWidgets('a message that does not say when it was sent shows a time', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final stage = _Stage(app);
      await stage.draw(
        IRCMessage.fromString(chatLine('Hi', tags: {'tmi-sent-ts': ''})),
        clock: TimestampType.twentyFour,
      );
      expect(stage.pieces.first['text'], matches(r'^\d\d:\d\d $'));
    });
  });

  runWidgetCases('irc/shown-channel', (tester, c) async {
    await withApp(tester, (app) async {
      final stage = _Stage(app);
      await stage.draw(
        IRCMessage.fromString(c.given['line']),
        channels: {
          for (final MapEntry(key: id, value: channel)
              in (c.given['channels'] as Json).entries)
            id: UserTwitch.fromJson({
              ...userJson(id: id, name: channel['name']),
              'profile_image_url': channel['picture'],
            }),
        },
        openChannel: c.given['openChannel'],
      );
      expect(stage.pieces, _expected(c.then['pieces']));
    });
  });

  runWidgetCases('irc/taps', (tester, c) async {
    await withApp(tester, (app) async {
      final opened = <Json>[];
      final stage = _Stage(app)..addEmotes(c.given['emotes']);
      await stage.draw(
        IRCMessage.fromString(c.given['line']),
        deleted: c.given['deleted'] ?? false,
        openLinksInBrowser: c.given['openLinksIn'] == 'browser',
        onTapSender: () => opened.add({'sender': true}),
        onTapPerson: (name) => opened.add({'person': name}),
        onTapDeleted: () => opened.add({'message': true}),
      );

      final text = find.textRange.ofSubstring(c.when.single['tap']);
      expect(text, findsOne);

      // An address the app can't open throws, and in the app nobody hears it.
      // Any other error is a real failure, like a tap that hits nothing.
      final errors = <Object?>[];
      await runZonedGuarded(
        () => tester.tapOnText(text),
        (error, _) => errors.add(error),
      );
      await tester.pump(kDoubleTapTimeout);
      errors.add(tester.takeException());
      expect(
        errors.nonNulls,
        everyElement(anyOf(isArgumentError, isFormatException)),
      );
      opened.addAll([
        for (final link in app.phone.links.opened)
          {'link': link.url, 'in': link.inApp ? 'app' : 'browser'},
      ]);

      expect(opened.singleOrNull, c.then['opens']);
      expect(opened.length, lessThan(2));
    });
  });
}

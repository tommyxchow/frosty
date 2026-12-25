/// The real chat screen with a made-up server, read back as text.
library;

import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/chat/stores/chat_store.dart';
import 'package:frosty/screens/channel/chat/stores/chat_tabs_store.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_message.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_tabs.dart';
import 'package:frosty/widgets/chat_input/chat_text_field.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/fake_sockets.dart';
import '../../../support/records.dart';
import '../../../support/test_app.dart';

export '../../../support/cases.dart';
export '../../../support/fake_sockets.dart';
export '../../../support/fake_web_view.dart' show findWebView;
export '../../../support/records.dart';
export '../../../support/test_app.dart';

const usersUrl = 'https://api.twitch.tv/helix/users';

/// Long enough for a sheet, a menu or a fade to finish.
const _animation = Duration(milliseconds: 400);

/// Runs [body] on the chat screen of MapleTree's channel, id 2002.
///
/// Willow, id 9001, is signed in unless [signedIn] is false or [signedInAs] is
/// somebody else. [answers] sets up
/// the servers before the app starts, like emotes and badges.
Future<void> withChat(
  WidgetTester tester,
  Future<void> Function(ChatScreen screen) body, {
  Map<String, dynamic> settings = const {},
  Map<String, Object> preferences = const {},
  bool signedIn = true,
  Json? signedInAs,
  bool moderator = false,
  List<String> moderates = const [],
  List<Json> blocked = const [],
  bool join = true,
  Size size = phonePortrait,
  void Function(TestApp app)? answers,
}) => ignoringPictures(
  () => withApp(tester, settings: settings, preferences: preferences, (
    app,
  ) async {
    answers?.call(app);
    if (signedIn) {
      await app.signIn(
        user: signedInAs,
        moderator: moderator,
        moderates: moderates,
        blocked: blocked,
      );
    }
    await body(await ChatScreen.open(app, join: join, size: size));
  }),
);

/// Runs a test without failing it for its pictures. Every one fails to
/// download, whenever the disk gets to it.
Future<void> ignoringPictures(Future<void> Function() test) async {
  final report = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.library != 'image resource service') report!(details);
  };
  try {
    await test();
  } finally {
    FlutterError.onError = report;
  }
}

/// Runs [body] and returns the errors nobody handled, which the app would
/// report as crashes. A plain test stops at the first one.
Future<List<Object>> crashesFrom(
  WidgetTester tester,
  Future<void> Function() body,
) async {
  final crashes = <Object>[];
  final done = Completer<void>();
  runZonedGuarded(() async {
    try {
      await body();
      done.complete();
    } catch (e, stack) {
      done.completeError(e, stack);
    }
  }, (error, _) => crashes.add(error));
  await done.future;
  if (tester.takeException() case final Object crash) crashes.add(crash);
  return crashes;
}

/// The chat screen, opened by [withChat].
class ChatScreen {
  ChatScreen._(this.app, this.tabs);

  final TestApp app;
  final ChatTabsStore tabs;

  WidgetTester get tester => app.tester;
  ChatStore get chat => tabs.activeChatStore;

  /// The message at the top of the screen that goes away after a while.
  String? get notification => tabs.tabs.first.chatStore!.notification;

  /// The connection of the channel that was opened first.
  late FakeConnection server;

  /// Opens the screen. Unless [join] is false, chat has connected and shows
  /// its welcome.
  static Future<ChatScreen> open(
    TestApp app, {
    bool join = true,
    Size size = phonePortrait,
  }) async {
    final tabs = ChatTabsStore(
      twitchApi: app.twitchApi,
      bttvApi: app.bttvApi,
      ffzApi: app.ffzApi,
      sevenTVApi: app.sevenTVApi,
      authStore: app.auth,
      settingsStore: app.settings,
      globalAssetsStore: app.globalAssets,
      primaryChannelId: '2002',
      primaryChannelLogin: 'mapletree',
      primaryDisplayName: 'MapleTree',
    );
    app.onClose(tabs.dispose);
    final screen = ChatScreen._(app, tabs);
    await app.show(
      Scaffold(body: ChatTabs(chatTabsStore: tabs)),
      size: size,
    );
    if (join) screen.server = await screen.joined('mapletree');
    return screen;
  }

  /// Opens a second chat, and waits until the app is in it.
  Future<FakeConnection> addChat({String id = '1002', String name = 'Fern'}) {
    tabs.addTab(
      channelId: id,
      channelLogin: name.toLowerCase(),
      displayName: name,
    );
    return joined(name.toLowerCase());
  }

  /// Ticks or unticks [option] in the menu beside the open chats.
  Future<void> toggleOption(String option) async {
    await tap(find.byTooltip('Chat options'));
    await tap(find.text(option));
    await tapAway();
  }

  /// Lets the app into the chat of [login], and waits for its emotes.
  Future<FakeConnection> joined(String login) async {
    FakeConnection? connection() => app.sockets.chat.connections
        .where((c) => c.isOpen && c.received.contains('JOIN #$login'))
        .lastOrNull;
    await tester.pumpUntil(
      () => connection() != null,
      waitingFor: 'the app to join $login',
    );
    final server = connection()!;
    server.send(':tmi.twitch.tv 001 willow :Welcome, GLHF!\r\n');
    await tester.pumpUntilCaughtUp(server);
    await settle();
    return server;
  }

  /// Sends [lines] from the server and shows them.
  Future<void> receive(List<String> lines, {FakeConnection? from}) async {
    final connection = from ?? server;
    connection.send('${lines.join('\r\n')}\r\n');
    await tester.pumpUntilCaughtUp(connection);
    await settle();
  }

  /// Lets the next batch of messages in and any animation finish.
  Future<void> settle() async {
    await tester.pump();
    await tester.pump(_animation);
    await tester.pump(_animation);
  }

  Future<void> tap(Finder finder) async {
    await tester.tap(finder);
    await settle();
  }

  /// Taps the picture called [name], like an emote. It never loads, so nothing
  /// of its own is there to be hit, only what holds it.
  Future<void> tapPicture(String name) async {
    await tester.tap(findPicture(name).last, warnIfMissed: false);
    await settle();
  }

  Future<void> longPress(Finder finder) async {
    await tester.longPress(finder);
    await settle();
  }

  /// Taps [text] inside a longer line, like a name or a link. When it is there
  /// more than once, [within] says which one.
  Future<void> tapText(String text, {Finder? within}) async {
    await tester.tapOnText(
      find.textRange.ofSubstring(text, descendentOf: within),
    );
    await settle();
  }

  /// Opens the menu of the sheet about [name], who has written.
  Future<void> openPersonMenu(String name) async {
    await tapText(name);
    await tap(find.byTooltip('More').hitTestable());
  }

  /// Taps beside an open menu or sheet, which closes it.
  Future<void> tapAway() async {
    await tester.tapAt(const Offset(8, 200));
    await settle();
  }

  Finder get input => find.byType(ChatTextField).hitTestable();
  String get typed => chat.textController.text;
  bool get isTyping => chat.textFieldFocusNode.hasFocus;

  /// Taps the text field and types [text] over what was there.
  Future<void> type(String text) async {
    await tester.tap(input);
    await tester.pump();
    tester.testTextInput.enterText(text);
    await settle();
  }

  /// The messages on screen, top to bottom, each as the lines it shows.
  List<List<String>> get messages => [
    for (final message in messageFinders) linesIn(message),
  ];

  /// The messages on screen, top to bottom.
  List<Finder> get messageFinders {
    final found = find.byType(ChatMessage).hitTestable().evaluate().toList();
    double top(Element e) => tester.getTopLeft(find.byWidget(e.widget)).dy;
    found.sort((a, b) => top(a).compareTo(top(b)));
    return [for (final element in found) find.byWidget(element.widget)];
  }

  /// The message that shows [text].
  Finder message(String text) => messageFinders.lastWhere(
    (message) => linesIn(message).any((line) => line.contains(text)),
    orElse: () => throw TestFailure('No message shows "$text": $messages'),
  );

  /// The requests a tap made to [url], as `METHOD ?query`.
  List<String> asked(String url) => [
    for (final request in app.http.requestsTo(url))
      '${request.method} ${Uri.decodeQueryComponent(request.uri.query)}',
  ];

  /// Answers a lookup of one person, by login or by id.
  void knows(Json user) {
    for (final key in ['login', 'id']) {
      app.http.mock.onGet(
        usersUrl,
        queryParameters: {key: user[key]},
        (server) => server.reply(200, reply([user])),
      );
    }
  }

  /// Makes a lookup of [login] find nobody.
  void doesNotKnow(String login) => app.http.mock.onGet(
    usersUrl,
    queryParameters: {'login': login},
    (server) => server.reply(200, reply([])),
  );
}

/// What a person reads in [finder], line by line. A picture reads as its name
/// in brackets, and pictures on top of each other as `[tree+hat]`.
List<String> linesIn(Finder finder) {
  final lines = <String>[];
  void visit(Element element) {
    final widget = element.widget;
    // A picture that failed to load says so, but only in a test.
    if (widget is Icon || widget is CachedNetworkImage) return;
    if (widget is RichText) {
      final line = _read(element, widget.text).trim();
      if (line.isNotEmpty) lines.add(line);
      return;
    }
    element.visitChildren(visit);
  }

  visit(finder.evaluate().single);
  return lines;
}

String _read(Element element, InlineSpan text) {
  final embedded = <Element>[];
  element.visitChildren(embedded.add);
  final line = StringBuffer();
  var next = 0;
  text.visitChildren((span) {
    if (span is TextSpan) line.write(span.text);
    if (span is WidgetSpan) line.write(_readEmbedded(embedded[next++]));
    return true;
  });
  return '$line';
}

String _readEmbedded(Element element) {
  final pictures = <String>[];
  var words = '';
  void visit(Element element) {
    final widget = element.widget;
    if (widget is Tooltip) {
      pictures.add(widget.message!);
    } else if (_pictureOf(widget) case final picture?) {
      pictures.add(picture);
    } else if (widget is RichText) {
      words += widget.text.toPlainText();
    } else {
      element.visitChildren(visit);
    }
  }

  visit(element);
  if (pictures.isEmpty) return words;
  return '[${[if (words.isNotEmpty) words, ...pictures].join('+')}]';
}

/// The name in a picture's address: the emote's id, or the file's name.
String? _pictureOf(Widget widget) {
  final String url;
  if (widget is CachedNetworkImage) {
    url = widget.imageUrl;
  } else if (widget is SvgPicture) {
    final loader = widget.bytesLoader;
    if (loader is! SvgNetworkLoader) return null;
    url = loader.url;
  } else {
    return null;
  }
  final path = Uri.parse(url).pathSegments;
  final emote = path.indexWhere((part) => part == 'v2' || part == 'emote');
  return emote == -1 ? path.last.split('.').first : path[emote + 1];
}

/// The pictures on screen called [name].
Finder findPicture(String name) => find.byWidgetPredicate(
  (widget) => _pictureOf(widget) == name,
  description: 'a picture of $name',
);

/// The pictures in [finder], in reading order.
List<String> picturesIn(Finder finder) => [
  for (final element
      in find
          .descendant(
            of: finder,
            matching: find.byWidgetPredicate((w) => _pictureOf(w) != null),
          )
          .evaluate())
    _pictureOf(element.widget)!,
];

// ── Emotes and badges, as their servers send them ──

/// Where an emote comes from, in the words the cases use.
///
/// Each emote is its name, or `{"name": "SnowHat", "overlay": true}` for one
/// that is drawn on top of the emote before it.
void answerEmotes(TestApp app, Map<String, dynamic> bySource) {
  List<Json> of(String source) => [
    for (final entry in bySource[source] as List? ?? const [])
      if (entry is String) {'name': entry} else entry as Json,
  ];

  void answer(String url, Object body) =>
      app.http.mock.onGet(url, (server) => server.reply(200, body));

  Json bttv(Json e) => {'id': e['name'], 'code': e['name']};
  Json ffz(Json e) => {
    'name': e['name'],
    'height': 28,
    'width': 28,
    'owner': {'display_name': 'Juniper', 'name': 'juniper'},
    'urls': {
      '1': 'https://cdn.frankerfacez.com/emote/${e['name']}/1',
      '4': 'https://cdn.frankerfacez.com/emote/${e['name']}/4',
    },
  };
  Json sevenTV(Json e) => {
    'id': e['name'],
    'name': e['name'],
    'data': {
      'id': e['name'],
      'name': e['realName'] ?? e['name'],
      'flags': e['overlay'] == true ? 256 : 0,
      'owner': {'username': 'juniper', 'display_name': 'Juniper'},
      'host': {
        'url': '//cdn.7tv.app/emote/${e['name']}',
        'files': [
          {'name': '1x.webp', 'width': 28, 'height': 28, 'format': 'WEBP'},
        ],
      },
    },
  };

  const twitch = 'https://api.twitch.tv/helix/chat/emotes';
  answer(
    '$twitch/global',
    reply(of('Twitch global').map(twitchEmote).toList()),
  );
  answer(twitch, reply(of('Twitch channel').map(twitchEmote).toList()));
  answer(
    'https://api.betterttv.net/3/cached/emotes/global',
    of('BTTV global').map(bttv).toList(),
  );
  answer('https://api.betterttv.net/3/cached/users/twitch/2002', {
    'channelEmotes': of('BTTV channel').map(bttv).toList(),
    'sharedEmotes': of('BTTV shared').map(bttv).toList(),
  });
  answer('https://api.frankerfacez.com/v1/set/global', {
    'default_sets': [3],
    'sets': {
      '3': {'emoticons': of('FFZ global').map(ffz).toList()},
    },
  });
  answer('https://api.frankerfacez.com/v1/room/id/2002', {
    'room': {'set': 1},
    'sets': {
      '1': {'emoticons': of('FFZ channel').map(ffz).toList()},
    },
  });
  answer('https://7tv.io/v3/emote-sets/global', {
    'emotes': of('7TV global').map(sevenTV).toList(),
  });
  answer('https://7tv.io/v3/users/twitch/2002', {
    'emote_set': {
      'id': 'emote-set-1',
      'emotes': of('7TV channel').map(sevenTV).toList(),
    },
  });
}

Json twitchEmote(Json emote) => {
  'id': emote['name'],
  'name': emote['name'],
  'emote_type': emote['type'],
  'owner_id': emote['owner'],
};

/// The person's own emotes, by emote set id. Send [globalUserState] with the
/// ids afterwards, as Twitch does after signing in.
void answerEmoteSets(TestApp app, Map<String, List<Json>> sets) {
  sets.forEach((id, emotes) {
    app.http.mock.onGet(
      'https://api.twitch.tv/helix/chat/emotes/set',
      queryParameters: {'emote_set_id': id},
      (server) => server.reply(200, reply(emotes.map(twitchEmote).toList())),
    );
  });
}

String globalUserState(Iterable<String> emoteSets) =>
    '@display-name=Willow;emote-sets=${emoteSets.join(',')};user-id=9001 '
    ':tmi.twitch.tv GLOBALUSERSTATE';

/// How Twitch describes the signed-in person in this channel. It also answers
/// each message they send, and then [id] is the message's.
String userState({bool mod = false, bool subscriber = false, String? id}) =>
    '@color=#1E90FF;display-name=Willow;${id == null ? '' : 'id=$id;'}'
    'mod=${mod ? 1 : 0};subscriber=${subscriber ? 1 : 0} '
    ':tmi.twitch.tv USERSTATE #mapletree';

/// Badges by service. Twitch's are `{"moderator/1": "Moderator"}`, and the
/// others say who has each, like `{"Supporter": ["1001"]}`.
void answerBadges(TestApp app, Map<String, dynamic> byService) {
  Json of(String service) => byService[service] as Json? ?? const {};
  void answer(String url, Object body) =>
      app.http.mock.onGet(url, (server) => server.reply(200, body));
  String picture(String name) => 'https://example.com/$name.png';

  answer(
    'https://api.twitch.tv/helix/chat/badges/global',
    reply([
      for (final MapEntry(:key, :value) in of('Twitch').entries)
        {
          'set_id': key.split('/').first,
          'versions': [
            {
              'id': key.split('/').last,
              'title': value,
              'description': value,
              'image_url_1x': picture(value),
              'image_url_2x': picture(value),
              'image_url_4x': picture(value),
            },
          ],
        },
    ]),
  );
  answer('https://api.betterttv.net/3/cached/badges', [
    for (final MapEntry(:key, :value) in of('BTTV').entries)
      for (final user in value as List)
        {
          'providerId': user,
          'badge': {'description': key, 'svg': picture(key)},
        },
  ]);
  answer('https://api.frankerfacez.com/v1/badges/ids', {
    'badges': [
      for (final (id, name) in of('FFZ').keys.indexed)
        {
          'id': id,
          'title': name,
          'color': '#228B22',
          'urls': {
            for (final size in ['1', '2', '4']) size: picture(name),
          },
        },
    ],
    'users': {
      for (final (id, users) in of('FFZ').values.indexed)
        '$id': [for (final user in users as List) int.parse(user as String)],
    },
  });
}

/// Whether [message] is drawn fainter than the others.
bool isFaint(Finder message) => find
    .descendant(
      of: message,
      matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity < 1),
    )
    .evaluate()
    .isNotEmpty;

/// Whether [message] has the colored edge that makes it stand out.
bool isHighlighted(Finder message) => find
    .descendant(
      of: message,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            switch (widget.decoration) {
              BoxDecoration(border: Border(:final left)) => left.width > 0,
              _ => false,
            },
      ),
    )
    .evaluate()
    .isNotEmpty;

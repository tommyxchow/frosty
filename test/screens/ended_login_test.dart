import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_tabs.dart';
import 'package:frosty/screens/home/home.dart';
import 'package:frosty/screens/home/home_store.dart';
import 'package:frosty/screens/home/top/top.dart';
import 'package:frosty/screens/settings/account/blocked_users.dart';
import 'package:frosty/utils/twitch_oauth_scopes.dart';
import 'package:frosty/widgets/frosty_dialog.dart';
import 'package:frosty/widgets/frosty_notification.dart';
import 'package:material_ui/material_ui.dart';

import 'channel/chat/chat_screen.dart';
import 'home/home_support.dart';

const _refused = "Twitch didn't allow this. Try again, or log in.";

/// A place in the app where Twitch can refuse something.
typedef _Place = ({
  /// What it says when Twitch refuses this but the login still works.
  String notice,

  /// Signs in and opens the place. [refuse] has Twitch say no from then on.
  /// Then this does what Twitch refuses.
  Future<void> Function(WidgetTester tester, _Run run) ask,
});

typedef _Run =
    Future<void> Function(
      Future<void> Function(TestApp app, void Function() refuse) body,
    );

void main() {
  final places = <String, _Place>{
    'pulling down the followed channels': (
      notice: _refused,
      ask: (tester, run) => run((app, refuse) async {
        await _openHome(tester, app);
        refuse();
        await tester.pullDown();
      }),
    ),
    'pulling them down with a pinned one': (
      notice: _refused,
      ask: (tester, run) => run((app, refuse) async {
        await _openHome(tester, app);
        app.settings.pinnedChannelIds = ['rowan'];
        await tester.settle();
        refuse();
        await tester.pullDown();
      }),
    ),
    'pulling down the top streams': (
      notice: _refused,
      ask: (tester, run) => run((app, refuse) async {
        await _openTop(tester, app);
        refuse();
        await tester.pullDown();
      }),
    ),
    'pulling down the categories': (
      notice: _refused,
      ask: (tester, run) => run((app, refuse) async {
        await _openTop(tester, app);
        await tester.tapAndWait(find.text('Categories'));
        refuse();
        await tester.fling(find.text('Gardening'), const Offset(0, 400), 1000);
        for (var i = 0; i < 4; i++) {
          await tester.slideIn();
        }
      }),
    ),
    'coming back to old streams': (
      notice: _refused,
      ask: (tester, run) => run((app, refuse) async {
        await _comeBackTo(tester, app, 'Streams', refuse);
      }),
    ),
    'coming back to old categories': (
      notice: _refused,
      ask: (tester, run) => run((app, refuse) async {
        await _comeBackTo(tester, app, 'Categories', refuse);
      }),
    ),
    'going to a channel by its name': (
      notice: _refused,
      ask: (tester, run) => run((app, refuse) async {
        app.twitchAnswers([
          {
            'asked': '/search/channels',
            'gives': {'channels': <String>[]},
          },
        ]);
        await _openHome(tester, app);
        await tester.tapAndWait(find.text('Search'));
        await tester.enterText(find.byType(TextField), 'fern');
        await tester.after(1);
        refuse();
        await tester.tapAndWait(find.text('Go to channel "fern"'));
      }),
    ),
    'pulling down the blocked users': (
      notice: "Couldn't load your blocked users",
      ask: (tester, run) => run((app, refuse) async {
        await app.show(Scaffold(body: BlockedUsers(authStore: app.auth)));
        await tester.settle();
        refuse();
        await tester.pullDown();
      }),
    ),
    'banning somebody': (
      notice: "Couldn't ban Rowan. $_refused",
      ask: (tester, run) => run((app, refuse) async {
        final screen = await ChatScreen.open(app);
        await screen.receive([chatLine('Good morning')]);
        await screen.longPress(screen.messageFinders.last);
        refuse();
        await screen.tap(find.text('Ban'));
      }),
    ),
    'looking up somebody in chat': (
      notice: 'Couldn\'t look up "fern"',
      ask: (tester, run) => run((app, refuse) async {
        final screen = await ChatScreen.open(app);
        await screen.receive([chatLine('Hello @fern')]);
        refuse();
        await screen.tapText('@fern');
      }),
    ),
    'saving a color for the name': (
      notice: "Couldn't change your username color. Try again.",
      ask: (tester, run) => run((app, refuse) async {
        app.http.mock.onGet(
          'https://api.twitch.tv/helix/chat/color',
          (server) => server.reply(
            200,
            reply([
              {'user_id': '9001', 'color': '#8a2be2'},
            ]),
          ),
        );
        final screen = await ChatScreen.open(app);
        await screen.receive([userState()]);
        await screen.tap(find.byTooltip('More'));
        await screen.tap(find.text('Username color'));
        await screen.tap(find.text('Coral'));
        refuse();
        await screen.tap(find.text('Save'));
      }),
    ),
  };

  final dialog = find.text('Twitch ended your login');

  for (final MapEntry(key: what, value: place) in places.entries) {
    Future<void> refused(
      WidgetTester tester, {
      required bool hasEnded,
      required void Function(TestApp app) then,
      Duration? behind,
    }) => place.ask(tester, (body) {
      return withApp(tester, (app) async {
        await app.signIn(moderator: true, moderates: ['2002']);
        await body(app, () {
          app.http.dio.httpClientAdapter = _Refusing(
            app.http.dio.httpClientAdapter,
            hasEnded: hasEnded,
            behind: behind,
          );
          if (behind != null) app.twitchApi.getTopCategories().ignore();
        });
        await tester.after(5);
        await tester.settle();
        then(app);
        // Notices go away by themselves, and those timers have to end.
        await tester.pump(const Duration(seconds: 10));
        await tester.settle();
      });
    });

    for (final (moment, behind) in [
      ('after the login has ended', null),
      // Going on as a guest takes a while too.
      ('while they are being logged out', const Duration(milliseconds: 600)),
      ('when the dialog is already there', const Duration(seconds: 2)),
    ]) {
      testWidgets('$what $moment shows only the dialog', (tester) async {
        await refused(
          tester,
          hasEnded: true,
          behind: behind,
          then: (app) {
            expect(app.auth.isLoggedIn, isFalse);
            expect(dialog.hitTestable(), findsOneWidget);
            expect(find.byType(SnackBar), findsNothing);
            expect(find.byType(FrostyNotification), findsNothing);
            expect(find.textContaining("didn't allow this"), findsNothing);
            for (final chat in find.byType(ChatTabs).evaluate()) {
              final tabs = (chat.widget as ChatTabs).chatTabsStore;
              expect(tabs.activeChatStore.notification, isNull);
            }
          },
        );
      });
    }

    testWidgets('$what while logged in says that Twitch refused it', (
      tester,
    ) async {
      await refused(
        tester,
        hasEnded: false,
        then: (app) {
          expect(app.auth.isLoggedIn, isTrue);
          expect(find.byType(FrostyDialog), findsNothing);
          expect(find.text(place.notice), findsWidgets);
        },
      );
    });
  }

  testWidgets('a page that has nothing to show yet loads once the dialog is '
      'closed', (tester) async {
    await withApp(tester, (app) async {
      await app.signIn();
      _answerLists(app);
      app.http.dio.httpClientAdapter = _Refusing(
        app.http.dio.httpClientAdapter,
        hasEnded: true,
      );
      await _showTop(tester, app);
      expect(dialog, findsOneWidget);
      expect(find.textContaining("didn't allow this"), findsNothing);
      expect(find.text("Couldn't load streams"), findsOneWidget);

      await tester.tapAndWait(find.text('Not now'));
      expect(find.text('Rowan'), findsOneWidget);
    });
  });

  testWidgets('colors that are still open after the login has ended can be '
      'closed with Save', (tester) async {
    await places['saving a color for the name']!.ask(tester, (body) {
      return withApp(tester, (app) async {
        await app.signIn();
        await body(app, () {
          app.http.dio.httpClientAdapter = _Refusing(
            app.http.dio.httpClientAdapter,
            hasEnded: true,
            behind: const Duration(seconds: 5),
            guestTakes: const Duration(seconds: 3),
          );
          app.twitchApi.getTopCategories().ignore();
        });
        // Going on as a guest takes a while, and the user is gone by then.
        await tester.pumpUntil(
          () => app.auth.user.details == null,
          waitingFor: 'the logout to begin',
        );
        expect(app.auth.isLoggedIn, isTrue);
        await tester.tap(find.text('Coral').last);
        await tester.pump();
        expect(tester.takeException(), isNull);

        await tester.after(8);
        await tester.tapAndWait(find.text('Not now'));
        await tester.tapAndWait(find.text('Coral').last);
        await tester.tapAndWait(find.text('Save'));
        await tester.settle();
        expect(find.text('Save'), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
      });
    });
  });

  testWidgets('a color that needs a permission closes its menu, not the '
      'question about it', (tester) async {
    await places['saving a color for the name']!.ask(tester, (body) {
      return withApp(tester, (app) async {
        await app.signIn(withoutScope: 'user:manage:chat_color');
        await body(app, () {
          app.http.dio.httpClientAdapter = _Refusing(
            app.http.dio.httpClientAdapter,
            hasEnded: false,
          );
        });
        await tester.settle();
        expect(
          find.text('Frosty needs your permission').hitTestable(),
          findsOneWidget,
        );
        expect(find.text('Coral'), findsNothing);
        await tester.pump(const Duration(seconds: 10));
      });
    });
  });
}

void _answerLists(TestApp app) => app.twitchAnswers([
  for (final asked in [
    '/streams',
    '/streams?user_id=rowan&first=100',
    '/streams/followed?user_id=9001',
  ])
    {
      'asked': asked,
      'gives': {
        'streams': ['Rowan'],
      },
    },
  {
    'asked': '/games/top',
    'gives': {
      'categories': ['Gardening'],
    },
  },
]);

Future<void> _openHome(WidgetTester tester, TestApp app) async {
  _answerLists(app);
  await app.show(const Home());
  await tester.settle();
  // The release notes open by themselves the first time.
  if (find.byTooltip('Back').evaluate().isNotEmpty) {
    await tester.tapAndWait(find.byTooltip('Back'));
  }
}

Future<void> _openTop(WidgetTester tester, TestApp app) async {
  _answerLists(app);
  await _showTop(tester, app);
}

Future<void> _showTop(
  WidgetTester tester,
  TestApp app, {
  DateTime Function() now = DateTime.now,
}) async {
  final store = HomeStore(authStore: app.auth);
  app.onClose(store.dispose);
  await app.show(
    Scaffold(
      body: TopSection(homeStore: store, now: now),
    ),
  );
  await tester.settle();
}

/// Leaves the app with [list] open, and comes back when it is old.
Future<void> _comeBackTo(
  WidgetTester tester,
  TestApp app,
  String list,
  void Function() refuse,
) async {
  var now = DateTime.parse(recordTime);
  _answerLists(app);
  await _showTop(tester, app, now: () => now);
  await tester.tapAndWait(find.text(list));
  now = now.add(const Duration(minutes: 5));
  refuse();
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.slideIn();
}

/// Twitch, once it refuses whatever comes with the login. A guest still gets
/// answers from [_others].
class _Refusing implements HttpClientAdapter {
  _Refusing(
    this._others, {
    required this.hasEnded,
    this.behind,
    this.guestTakes = const Duration(milliseconds: 400),
  });

  final HttpClientAdapter _others;

  /// Whether the login is no good anymore, or only not good enough for this.
  final bool hasEnded;

  /// How long after the first refused request the others are. Checking the login
  /// takes 400 milliseconds then, and going on as a guest [guestTakes].
  final Duration? behind;
  final Duration guestTakes;

  var _isFirst = true;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final behind = this.behind;
    if (behind != null) {
      final isCheck = options.uri.path == '/oauth2/validate';
      if (isCheck) {
        final isGuest = !'${options.headers['Authorization']}'.endsWith(
          ' FAKE-TOKEN',
        );
        await Future<void>.delayed(
          isGuest ? guestTakes : const Duration(milliseconds: 400),
        );
      } else if (!_isFirst) {
        await Future<void>.delayed(behind);
      }
      _isFirst = false;
    }
    final header = '${options.headers['Authorization']}';
    if (!header.endsWith(' FAKE-TOKEN')) {
      return _others.fetch(options, requestStream, cancelFuture);
    }
    final isCheck = options.uri.path == '/oauth2/validate';
    return ResponseBody.fromString(
      jsonEncode(
        isCheck && !hasEnded
            ? {
                'user_id': '9001',
                'scopes': twitchSignInScopes(
                  extra: {TwitchFeature.moderatorTools},
                ),
              }
            : {'status': 401, 'message': 'Invalid OAuth token'},
      ),
      isCheck && !hasEnded ? 200 : 401,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) => _others.close(force: force);
}

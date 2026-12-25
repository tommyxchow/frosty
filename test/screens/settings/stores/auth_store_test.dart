import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/utils/twitch_oauth_scopes.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/cases.dart';
import '../../../support/test_app.dart';
import 'fake_twitch.dart';

void main() {
  runWidgetCases('sign-in/opening-the-app', _playCase);
  runWidgetCases('sign-in/no-connection', _playCase);
  runWidgetCases('sign-in/signing-in', _playCase);
  runWidgetCases('sign-in/signing-out', _playCase);
  runWidgetCases('sign-in/moderator-tools', _playCase);
  runWidgetCases('sign-in/more-emotes', _playCase);
  runWidgetCases('sign-in/web-session', _playCase);
  runWidgetCases('sign-in/blocked-users', _playCase);
}

/// Plays a case about who is signed in: the phone and Twitch start as `given`,
/// `when` happens step by step, and `then` is what the app knows afterwards.
Future<void> _playCase(WidgetTester tester, Case c) async {
  final given = c.given as Map<String, dynamic>;
  await withApp(
    tester,
    startUp: false,
    secureStorage: Map.from(given['saved'] as Map? ?? {}),
    (app) async {
      final twitch = FakeTwitch(
        app.http,
        accounts: given['tokens'] as Map<String, dynamic>? ?? {},
        blockedPages: [
          for (final page in given['blockedPages'] as List? ?? [])
            [
              for (final user in page as List)
                FakeTwitch.blocked(
                  id: user['id'] as String,
                  name: user['name'] as String,
                  login: user['login'] as String?,
                ),
            ],
        ],
        moderates: given['moderates'] as List? ?? [],
        people: given['people'] as Map<String, dynamic>? ?? {},
      );
      app.phone.cookies.twitchToken = given['webCookie'] as String?;
      await app.show(const Scaffold());
      final uncaught = <Object>[];

      for (final step in c.when.cast<Map<String, dynamic>>()) {
        await _play(step, tester, app, twitch, uncaught);
      }

      final auth = app.auth;
      final dialog = tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data)
          .toList();
      final now = <String, Object?>{
        'signedIn': auth.isLoggedIn,
        'user': auth.user.details?.id,
        'token': auth.token,
        'permissions': [...auth.grantedScopes],
        'moderatorTools': auth.hasModeratorScopes,
        'everyEmote': auth.isAllowed(TwitchFeature.everyEmote),
        'offersMoreEmotes': auth.shouldOffer(TwitchFeature.everyEmote),
        'webSession': auth.gqlToken,
        'connectionProblem': auth.error != null,
        'blocked': [
          for (final user in auth.user.blockedUsers) user.displayName,
        ],
        'blockedLogins': [
          for (final user in auth.user.blockedUsers) user.userLogin,
        ],
        'moderates': [...auth.user.moderatedChannels],
        'saved': {...app.phone.secureStorage.values},
        'asked': [...twitch.asked],
        'crashLabels': {
          ...app.phone.firebase.keys,
          'user': app.phone.firebase.userId,
        },
        'dialog': dialog,
        'uncaught': [for (final error in uncaught) '$error'],
      };
      final then = {'uncaught': <String>[], ...c.then as Map<String, dynamic>};
      expect(then.keys, everyElement(isIn(now.keys)));
      expect({for (final key in then.keys) key: now[key]}, then);
      // Someone offline is tried again until Twitch answers.
      twitch.slow.clear();
      await tester.pumpThrough(auth.logout());
    },
  );
}

Future<void> _play(
  Map<String, dynamic> step,
  WidgetTester tester,
  TestApp app,
  FakeTwitch twitch,
  List<Object> uncaught,
) async {
  /// Does what a tap does: starts [work] with nobody there to catch a failure.
  Future<void> run(Future<void> Function() work) {
    final done = Completer<void>();
    runZonedGuarded(
      () => work().whenComplete(done.complete),
      (error, _) => uncaught.add(error),
    );
    return tester.pumpThrough(done.future);
  }

  final token = step['token'] as String?;
  switch (step) {
    case {'app': 'starts'}:
      await run(() => app.auth.init());
    case {'app': 'is starting'}:
      app.auth.init().ignore();
    case {'person': 'signs in', 'after': final num seconds}:
      app.auth.login(token: token!).ignore();
      await tester.pump(Duration(milliseconds: (seconds * 1000).round()));
    case {'person': 'signs in'}:
      await run(() => app.auth.login(token: token!));
    case {'person': 'pastes a token'}:
      await run(() => app.auth.login(token: token!, isPasted: true));
    case {'person': 'allows moderator tools', 'after': final num seconds}:
      app.auth
          .allowFeature(TwitchFeature.moderatorTools, token: token!)
          .ignore();
      await tester.pump(Duration(milliseconds: (seconds * 1000).round()));
    case {'person': 'allows moderator tools'}:
      await run(
        () =>
            app.auth.allowFeature(TwitchFeature.moderatorTools, token: token!),
      );
    case {'person': 'allows more emotes'}:
      await run(
        () => app.auth.allowFeature(TwitchFeature.everyEmote, token: token!),
      );
    case {'person': "doesn't want more emotes"}:
      await run(() => app.auth.closeOffer(TwitchFeature.everyEmote));
    case {'person': 'signs out', 'after': final num seconds}:
      app.auth.logout().ignore();
      await tester.pump(Duration(milliseconds: (seconds * 1000).round()));
    case {'person': 'signs out'}:
      await run(() => app.auth.logout());
    case {'person': 'blocks', 'after': final num seconds}:
      app.auth.user
          .block(
            targetId: step['id'] as String,
            displayName: step['name'] as String,
          )
          .ignore();
      await tester.pump(Duration(milliseconds: (seconds * 1000).round()));
    case {'person': 'blocks'}:
      await run(
        () => app.auth.user.block(
          targetId: step['id'] as String,
          displayName: step['name'] as String,
        ),
      );
    case {'person': 'unblocks'}:
      await run(() => app.auth.user.unblock(targetId: step['id'] as String));
    case {'person': 'refreshes the block list', 'after': final num seconds}:
      app.auth.user.refreshBlockedUsers().ignore();
      await tester.pump(Duration(milliseconds: (seconds * 1000).round()));
    case {'person': 'refreshes the block list'}:
      await run(() => app.auth.user.refreshBlockedUsers());
    case {'person': 'opens a chat'}:
      await run(() => app.auth.user.refreshModeratedChannels());
    case {'phone': 'fails to read cookies'}:
      app.phone.cookies.failing = true;
    case {'twitch': 'rejects the web session'}:
      await run(() => app.auth.invalidateGqlToken());
    case {'twitch': 'revokes'}:
      twitch.revoke(token!);
    case {'twitch': 'fails', 'at': final String path, 'with': final int status}:
      twitch.failing[path] = status;
    case {'twitch': 'is slow', 'at': final String path, 'by': final num by}:
      twitch.slow[path] = by;
    case {'twitch': 'makes them a moderator of'}:
      twitch.moderates.add(step['channel'] as String);
    case {'twitch': 'recovers'}:
      twitch.failing.clear();
    case {'phone': 'goes offline'}:
      twitch.offline = true;
    case {'phone': 'gets the page of a hotel network'}:
      twitch.behindPortal = true;
    case {'phone': 'gets past the page of the hotel network'}:
      twitch.behindPortal = false;
    case {'phone': 'comes online'}:
      twitch.offline = false;
    case {'phone': 'locks its storage'}:
      app.phone.secureStorage.failing = true;
    case {'phone': "can't read", 'entries': final List<dynamic> keys}:
      app.phone.secureStorage.unreadable.addAll(keys.cast());
    case {'phone': 'unlocks its storage'}:
      app.phone.secureStorage.failing = false;
    case {'after': final num seconds}:
      await tester.pump(Duration(milliseconds: (seconds * 1000).round()));
    default:
      throw ArgumentError('Unknown step $step');
  }
  // Lets what the step started in the background finish.
  for (var i = 0; i < 20; i++) {
    await tester.pump(Duration.zero);
  }
}

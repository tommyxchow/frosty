import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'sign_in_harness.dart';

const _willow = (id: '9001', scopes: ['chat:read']);
const _hazel = (id: '9002', scopes: ['chat:read']);

const _saved = {
  'user_token': 'FAKE-WILLOW',
  'gql_token': 'FAKE-WEB',
  'default_token': 'FAKE-GUEST',
  'last_user_id': '9001',
};

void main() {
  Future<SignInHarness> open(
    WidgetTester tester, {
    bool offline = false,
    int? failingWith,
    Map<String, Future<void>> held = const {},
  }) async {
    final app = await SignInHarness.start(
      saved: _saved,
      accounts: {
        'FAKE-WILLOW': _willow,
        'FAKE-HAZEL': _hazel,
        'FAKE-GUEST': guest,
      },
    );
    app
      ..offline = offline
      ..failingWith = failingWith
      ..held.addAll(held);
    app.auth.init();
    await tester.settleRequests();
    return app;
  }

  Future<void> wait(WidgetTester tester, Duration time) async {
    for (var left = time.inSeconds; left > 0; left -= 10) {
      await tester.pump(const Duration(seconds: 10));
      await tester.settleRequests();
    }
  }

  testWidgets('ten minutes with no connection keeps the sign-in, and it is '
      'back once there is one', (tester) async {
    final app = await open(tester, offline: true);

    await wait(tester, const Duration(minutes: 10));
    expect(app.saved, _saved);
    expect(app.auth.token, 'FAKE-WILLOW');
    expect(app.auth.gqlToken, 'FAKE-WEB');

    app.offline = false;
    await wait(tester, const Duration(minutes: 1));
    expect(app.auth.isLoggedIn, isTrue);
    expect(app.auth.user.details?.id, '9001');
    expect(app.saved, _saved);

    // Signed in again, so there is nothing left to check.
    app.asked.clear();
    await wait(tester, const Duration(minutes: 1));
    expect(app.asked, isEmpty);
  });

  testWidgets('trouble at Twitch keeps the sign-in too', (tester) async {
    final app = await open(tester, failingWith: 503);

    await wait(tester, const Duration(minutes: 10));
    expect(app.saved, _saved);

    // Five quick tries, then one a minute.
    expect(app.asked, hasLength(lessThan(20)));

    app.failingWith = null;
    await wait(tester, const Duration(minutes: 1));
    expect(app.auth.isLoggedIn, isTrue);
  });

  testWidgets('a sign-in Twitch refuses after a start with no connection is '
      'removed', (tester) async {
    final app = await open(tester, offline: true);
    await wait(tester, const Duration(minutes: 2));
    expect(app.saved, _saved);

    app
      ..accounts.remove('FAKE-WILLOW')
      ..offline = false;
    await wait(tester, const Duration(minutes: 1));

    expect(app.auth.isLoggedIn, isFalse);
    expect(app.auth.token, 'FAKE-GUEST');
    expect(app.saved, {'default_token': 'FAKE-GUEST', 'last_user_id': '9001'});
    app.asked.clear();
    await wait(tester, const Duration(minutes: 1));
    expect(app.asked, isEmpty);
  });

  testWidgets('a connection lost halfway through the check at the start is '
      'waited out too', (tester) async {
    final profile = Completer<void>();
    final app = await open(
      tester,
      held: {'/users as FAKE-WILLOW': profile.future},
    );
    expect(app.asked.last, '/users as FAKE-WILLOW');
    profile.completeError(Exception('FAKE-DROPPED'));
    await tester.settleRequests();
    expect(app.auth.isLoggedIn, isFalse);

    app.held.clear();
    await wait(tester, const Duration(seconds: 10));

    expect(app.auth.isLoggedIn, isTrue);
    expect(app.auth.error, isNull);
  });

  testWidgets('the old sign-in is not checked during a slow new one', (
    tester,
  ) async {
    final app = await open(tester, offline: true);
    app.offline = false;
    final profile = Completer<void>();
    app.held['/users as FAKE-HAZEL'] = profile.future;
    app.auth.login(token: 'FAKE-HAZEL');
    await tester.settleRequests();
    expect(app.asked.last, '/users as FAKE-HAZEL');
    app.asked.clear();

    await wait(tester, const Duration(seconds: 20));
    expect(app.asked, isEmpty);
    profile.complete();
    await tester.settleRequests();
    expect(app.auth.user.details?.id, '9002');
  });

  testWidgets('a sign-in made while the old one is being refused stays', (
    tester,
  ) async {
    final app = await open(tester, offline: true);
    app
      ..accounts.remove('FAKE-WILLOW')
      ..offline = false;
    final refusal = Completer<void>();
    app.held['/validate as FAKE-WILLOW'] = refusal.future;
    await wait(tester, const Duration(seconds: 10));
    expect(app.asked.last, '/validate as FAKE-WILLOW');

    app.auth.login(token: 'FAKE-HAZEL');
    await tester.settleRequests();
    refusal.complete();
    await tester.settleRequests();

    expect(app.auth.isLoggedIn, isTrue);
    expect(app.auth.token, 'FAKE-HAZEL');
    expect(app.auth.user.details?.id, '9002');
    expect(app.saved['user_token'], 'FAKE-HAZEL');
  });

  testWidgets('a sign-in made while the old one is coming back is not mixed '
      'up with it', (tester) async {
    final app = await open(tester, offline: true);
    app.offline = false;
    final profile = Completer<void>();
    app.held['/users as FAKE-WILLOW'] = profile.future;
    await wait(tester, const Duration(seconds: 10));
    expect(app.asked.last, '/users as FAKE-WILLOW');

    app.auth.login(token: 'FAKE-HAZEL');
    await tester.settleRequests();
    profile.complete();
    await tester.settleRequests();

    expect(app.auth.token, 'FAKE-HAZEL');
    expect(app.auth.user.details?.id, '9002');
    expect(app.saved['user_token'], 'FAKE-HAZEL');
    expect(app.saved['last_user_id'], '9002');
  });

  testWidgets('a sign-in that fails for lack of a connection leaves the saved '
      'one being checked', (tester) async {
    final app = await open(tester, offline: true);
    app.auth.login(token: 'FAKE-HAZEL');
    await tester.settleRequests();
    expect(app.saved, _saved);

    app.offline = false;
    await wait(tester, const Duration(seconds: 10));

    expect(app.auth.isLoggedIn, isTrue);
    expect(app.auth.user.details?.id, '9001');
  });
}

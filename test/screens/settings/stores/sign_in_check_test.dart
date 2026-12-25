import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/main.dart';
import 'package:frosty/widgets/frosty_dialog.dart';
import 'package:material_ui/material_ui.dart';

import 'sign_in_harness.dart';

const _willow = (id: '9001', scopes: ['chat:read']);
const _hazel = (id: '9002', scopes: ['chat:read']);

void main() {
  Future<SignInHarness> open(WidgetTester tester) async {
    final app = await SignInHarness.start(
      saved: {'user_token': 'FAKE-WILLOW', 'default_token': 'FAKE-GUEST'},
      accounts: {
        'FAKE-WILLOW': _willow,
        'FAKE-HAZEL': _hazel,
        'FAKE-GUEST': guest,
      },
    );
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigatorKey, home: const Text('Home')),
    );
    app.auth.init();
    await tester.settleRequests();
    expect(app.auth.isLoggedIn, isTrue);
    app.asked.clear();
    return app;
  }

  Future<void> loadSomething(WidgetTester tester, SignInHarness app) async {
    app.auth.twitchApi.getTopStreams().ignore();
    await tester.settleRequests();
  }

  final question = find.text('Twitch ended your login');

  testWidgets('the sign-in is checked once an hour while the app is used', (
    tester,
  ) async {
    final app = await open(tester);

    app.now = app.now.add(const Duration(minutes: 59));
    await loadSomething(tester, app);
    expect(app.asked, ['/streams as FAKE-WILLOW']);
    app.asked.clear();

    app.now = app.now.add(const Duration(minutes: 1));
    await loadSomething(tester, app);
    await loadSomething(tester, app);
    expect(app.asked, [
      '/streams as FAKE-WILLOW',
      '/validate as FAKE-WILLOW',
      '/streams as FAKE-WILLOW',
    ]);
    expect(app.auth.isLoggedIn, isTrue);
    // This sign-in has fewer permissions than the app asks for. That only
    // matters once Twitch refuses something.
    expect(find.byType(FrostyDialog), findsNothing);
  });

  testWidgets('a check with no connection leaves the sign-in alone', (
    tester,
  ) async {
    final app = await open(tester);
    app.now = app.now.add(const Duration(hours: 1));
    app.offline = true;
    expect(app.auth.isSignInCheckDue, isTrue);
    await tester.runAsync(app.auth.checkSignIn);

    expect(app.auth.isLoggedIn, isTrue);
    expect(app.saved['user_token'], 'FAKE-WILLOW');
  });

  testWidgets(
    'a login made while the old sign-in is found to have ended wins',
    (tester) async {
      final app = await open(tester);
      app.accounts.remove('FAKE-WILLOW');
      final answer = Completer<void>();
      app.held['/validate as FAKE-WILLOW'] = answer.future;
      await loadSomething(tester, app);
      expect(app.asked.last, '/validate as FAKE-WILLOW');

      app.auth.login(token: 'FAKE-HAZEL');
      await tester.settleRequests();
      answer.complete();
      await tester.settleRequests();

      expect(app.auth.isLoggedIn, isTrue);
      expect(app.auth.token, 'FAKE-HAZEL');
      expect(app.saved['user_token'], 'FAKE-HAZEL');
      expect(question, findsNothing);
    },
  );

  testWidgets('a login made while the old sign-in is being forgotten wins', (
    tester,
  ) async {
    final app = await open(tester);
    app.accounts.remove('FAKE-WILLOW');
    final answer = Completer<void>();
    app.held['/validate as FAKE-GUEST'] = answer.future;
    await loadSomething(tester, app);
    expect(app.asked.last, '/validate as FAKE-GUEST');

    app.auth.login(token: 'FAKE-HAZEL');
    await tester.settleRequests();
    answer.complete();
    await tester.settleRequests();

    expect(app.auth.isLoggedIn, isTrue);
    expect(app.auth.token, 'FAKE-HAZEL');
    expect(app.saved['user_token'], 'FAKE-HAZEL');
  });

  testWidgets('a request from before they signed out asks nothing', (
    tester,
  ) async {
    final app = await open(tester);
    app.accounts.remove('FAKE-WILLOW');
    final answer = Completer<void>();
    app.held['/streams as FAKE-WILLOW'] = answer.future;
    await loadSomething(tester, app);
    app.auth.logout();
    await tester.settleRequests();
    app.asked.clear();
    answer.complete();
    await tester.settleRequests();

    expect(app.asked, isEmpty);
    expect(question, findsNothing);
  });

  testWidgets("a guest's token that ran out is replaced", (tester) async {
    final app = await open(tester);
    app.auth.logout();
    await tester.settleRequests();
    app.accounts.remove('FAKE-GUEST');

    await loadSomething(tester, app);

    expect(app.auth.token, 'FAKE-NEW-GUEST');
    expect(app.saved['default_token'], 'FAKE-NEW-GUEST');
    expect(question, findsNothing);
  });
}

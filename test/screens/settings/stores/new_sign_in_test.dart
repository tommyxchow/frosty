import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/main.dart' show navigatorKey;
import 'package:frosty/utils/twitch_oauth_scopes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'sign_in_harness.dart';

final _willow = (id: '9001', scopes: twitchSignInScopes());
final _willowMod = (
  id: '9001',
  scopes: twitchSignInScopes(extra: {TwitchFeature.moderatorTools}),
);
final _hazelMod = (id: '9002', scopes: _willowMod.scopes);

const _refused = "Twitch didn't accept that login. Please try again.";

void main() {
  late Route<void> loginPage;

  /// Opens the app on a home page with Twitch's login page on top of it.
  Future<void> openLoginPage(WidgetTester tester, SignInHarness app) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: const Scaffold(body: Text('Home')),
      ),
    );
    app.auth.init();
    await tester.settleRequests();
    loginPage = MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('Login page')),
    );
    navigatorKey.currentState!.push(loginPage);
    await tester.pumpAndSettle();
    app.asked.clear();
  }

  /// Twitch's page hands [token] to the app, then moves on to its home page.
  Future<void> finishLogin(
    WidgetTester tester,
    SignInHarness app,
    String token, {
    bool moderator = false,
  }) async {
    for (final url in [
      'https://twitch.tv/login#access_token=$token&token_type=bearer',
      'https://www.twitch.tv/?no-reload=true',
    ]) {
      app.auth.handleNavigation(
        request: NavigationRequest(url: url, isMainFrame: true),
        findLoginPage: () => loginPage,
        adds: moderator ? TwitchFeature.moderatorTools : null,
      );
      await tester.settleRequests();
    }
    await tester.pumpAndSettle();
  }

  testWidgets('a new sign-in is checked with its own token and has its own '
      'permissions', (tester) async {
    final app = await SignInHarness.start(
      saved: {'default_token': 'FAKE-GUEST'},
      accounts: {'FAKE-GUEST': guest, 'FAKE-WILLOW': _willowMod},
    );
    await openLoginPage(tester, app);

    await finishLogin(tester, app, 'FAKE-WILLOW');

    expect(app.asked.first, '/validate as FAKE-WILLOW');
    expect(app.auth.isLoggedIn, isTrue);
    expect(app.auth.grantedScopes, _willowMod.scopes);
    expect(app.auth.user.moderatedChannels, ['2002']);
    expect(app.saved['user_token'], 'FAKE-WILLOW');
    expect(find.text('Home'), findsOneWidget);
    expect(find.text(_refused), findsNothing);
  });

  testWidgets('signing in again works after the old sign-in ran out', (
    tester,
  ) async {
    final app = await SignInHarness.start(
      saved: {'user_token': 'FAKE-OLD'},
      accounts: {'FAKE-OLD': _willow, 'FAKE-NEW': _willow},
    );
    await openLoginPage(tester, app);
    app.accounts.remove('FAKE-OLD');

    await finishLogin(tester, app, 'FAKE-NEW');

    expect(app.auth.isLoggedIn, isTrue);
    expect(app.auth.token, 'FAKE-NEW');
    expect(app.saved['user_token'], 'FAKE-NEW');
    expect(find.text(_refused), findsNothing);
  });

  testWidgets('a login Twitch refuses changes nothing and says so', (
    tester,
  ) async {
    final app = await SignInHarness.start(
      saved: {'user_token': 'FAKE-WILLOW'},
      accounts: {'FAKE-WILLOW': _willow},
    );
    await openLoginPage(tester, app);
    final before = {...app.saved};

    await finishLogin(tester, app, 'FAKE-UNKNOWN');

    // Twitch's page closes itself, and the message has to outlive it.
    expect(find.text('Login page'), findsNothing);
    expect(find.text(_refused), findsOneWidget);
    expect(app.auth.isLoggedIn, isTrue);
    expect(app.auth.token, 'FAKE-WILLOW');
    expect(app.auth.grantedScopes, _willow.scopes);
    expect(app.saved, before);
  });

  testWidgets('a refusal that comes after the login page closed is shown too', (
    tester,
  ) async {
    final app = await SignInHarness.start(
      saved: {'user_token': 'FAKE-WILLOW'},
      accounts: {'FAKE-WILLOW': _willow},
    );
    await openLoginPage(tester, app);
    final answer = Completer<void>();
    app.held['/validate as FAKE-UNKNOWN'] = answer.future;

    await finishLogin(tester, app, 'FAKE-UNKNOWN');
    expect(find.text('Login page'), findsNothing);
    expect(find.text(_refused), findsNothing);

    answer.complete();
    await tester.settleRequests();
    await tester.pumpAndSettle();
    expect(find.text(_refused), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets("a token that belongs to nobody can't be used to sign in", (
    tester,
  ) async {
    final app = await SignInHarness.start(
      saved: {'default_token': 'FAKE-GUEST'},
      accounts: {'FAKE-GUEST': guest, 'FAKE-OTHER-GUEST': guest},
    );
    await openLoginPage(tester, app);

    await finishLogin(tester, app, 'FAKE-OTHER-GUEST');

    expect(find.text(_refused), findsOneWidget);
    expect(app.auth.token, 'FAKE-GUEST');
    expect(app.saved, {'default_token': 'FAKE-GUEST'});
  });

  testWidgets("a new account whose profile can't load doesn't get the old "
      'name', (tester) async {
    final app = await SignInHarness.start(
      saved: {'user_token': 'FAKE-WILLOW'},
      accounts: {'FAKE-WILLOW': _willow, 'FAKE-HAZEL': _hazelMod},
    );
    await openLoginPage(tester, app);
    final profile = Completer<void>();
    app.held['/users as FAKE-HAZEL'] = profile.future;

    await finishLogin(tester, app, 'FAKE-HAZEL');
    profile.completeError(Exception('FAKE-DROPPED'));
    await tester.settleRequests();

    expect(app.auth.user.details, isNull);
    expect(app.auth.isLoggedIn, isFalse);
    expect(app.saved['user_token'], 'FAKE-HAZEL');

    // Ten seconds later it is tried again.
    app.held.clear();
    await tester.pump(const Duration(seconds: 10));
    await tester.settleRequests();
    expect(app.auth.user.details?.id, '9002');
    expect(app.auth.isLoggedIn, isTrue);
  });

  testWidgets('signing in after a first open with no connection works, and '
      'clears the connection problem', (tester) async {
    final app = await SignInHarness.start(accounts: {'FAKE-WILLOW': _willow});
    app.offline = true;
    await openLoginPage(tester, app);
    expect(app.auth.error, isNotNull);
    app.offline = false;

    await finishLogin(tester, app, 'FAKE-WILLOW');

    expect(app.auth.isLoggedIn, isTrue);
    expect(app.auth.error, isNull);
  });

  testWidgets('moderator tools can be turned on', (tester) async {
    final app = await SignInHarness.start(
      saved: {'user_token': 'FAKE-WILLOW'},
      accounts: {'FAKE-WILLOW': _willow, 'FAKE-WILLOW-MOD': _willowMod},
    );
    await openLoginPage(tester, app);

    await finishLogin(tester, app, 'FAKE-WILLOW-MOD', moderator: true);

    expect(app.auth.hasModeratorScopes, isTrue);
    expect(app.auth.user.moderatedChannels, ['2002']);
    expect(app.saved['user_token'], 'FAKE-WILLOW-MOD');
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Moderator tools not enabled'), findsNothing);
  });

  testWidgets('leaving the page while moderator tools turn on closes nothing '
      'else', (tester) async {
    final app = await SignInHarness.start(
      saved: {'user_token': 'FAKE-WILLOW'},
      accounts: {'FAKE-WILLOW': _willow, 'FAKE-WILLOW-MOD': _willowMod},
    );
    await openLoginPage(tester, app);
    final navigator = navigatorKey.currentState!;
    navigator.pop();
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Channel')),
      ),
    );
    loginPage = MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('Login page')),
    );
    navigator.push(loginPage);
    await tester.pumpAndSettle();
    final answer = Completer<void>();
    app.held['/validate as FAKE-WILLOW-MOD'] = answer.future;
    await finishLogin(tester, app, 'FAKE-WILLOW-MOD', moderator: true);

    navigator.pop();
    await tester.pumpAndSettle();
    answer.complete();
    await tester.settleRequests();
    await tester.pumpAndSettle();

    expect(app.auth.hasModeratorScopes, isTrue);
    expect(find.text('Channel'), findsOneWidget);
  });

  testWidgets('the page closes with its help on top once moderator tools are '
      'on', (tester) async {
    final app = await SignInHarness.start(
      saved: {'user_token': 'FAKE-WILLOW'},
      accounts: {'FAKE-WILLOW': _willow, 'FAKE-WILLOW-MOD': _willowMod},
    );
    await openLoginPage(tester, app);
    showDialog<void>(
      context: navigatorKey.currentContext!,
      builder: (_) => const AlertDialog(content: Text('Help')),
    );
    await tester.pumpAndSettle();
    await finishLogin(tester, app, 'FAKE-WILLOW-MOD', moderator: true);

    expect(app.auth.hasModeratorScopes, isTrue);
    expect(find.text('Help'), findsNothing);
    expect(find.text('Login page'), findsNothing);
  });

  testWidgets('moderator tools refuse a different account', (tester) async {
    final app = await SignInHarness.start(
      saved: {'user_token': 'FAKE-WILLOW-MOD'},
      accounts: {'FAKE-WILLOW-MOD': _willowMod, 'FAKE-HAZEL': _hazelMod},
    );
    await openLoginPage(tester, app);

    await finishLogin(tester, app, 'FAKE-HAZEL', moderator: true);

    expect(app.auth.token, 'FAKE-WILLOW-MOD');
    expect(app.saved['user_token'], 'FAKE-WILLOW-MOD');
    expect(
      find.textContaining('Log in with the same Twitch account'),
      findsOneWidget,
    );
  });
}

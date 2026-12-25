import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/cases.dart';
import '../support/records.dart';
import '../support/test_app.dart';
import 'api_cases.dart';

void main() {
  final arguments = {
    for (final c in loadCases('api/when_a_call_fails'))
      (c.given as Json)['call'] as String: (c.given as Json)['with'] as Json?,
  };

  runWidgetCases('api/expired_sign_in', (tester, c) async {
    final Json given = c.given;
    final permissions = given['permissions'] as List?;
    await withApp(
      tester,
      secureStorage: {
        permissions == null ? 'default_token' : 'user_token': 'FAKE-TOKEN',
      },
      (app) async {
        _answerSigningIn(app, permissions);
        await tester.pumpThrough(app.auth.init());
        expect(app.auth.isLoggedIn, permissions != null);
        await app.show(const Text('Home'));

        app.http.dio.httpClientAdapter = _SameAnswer(
          given['everyServerAnswers'] as int,
          validPermissions: given['theSignInStillWorks'] == true
              ? permissions
              : null,
        );
        final apis = Apis(app.http.dio);
        for (final step in c.when.cast<Json>()) {
          if (step['theAppAsksFor'] case final List<dynamic> names) {
            await tester.pumpThrough(
              Future.wait([
                for (final name in names)
                  calls[name]!(
                    apis,
                    arguments[name] ?? const {},
                  ).then<void>((_) {}, onError: (_) {}),
              ]),
            );
          } else if (step['tap'] case final String button) {
            await tester.tap(find.text(button));
          } else if (step.containsKey('tapBeside')) {
            await tester.tapAt(const Offset(5, 5));
          } else if (step.containsKey('goBack')) {
            await tester.binding.handlePopRoute();
          } else {
            throw ArgumentError('No such step: $step');
          }
          await tester.pumpAndSettle();
        }

        final then = c.then as Json;
        if (then['signedIn'] case final bool signedIn) {
          expect(app.auth.isLoggedIn, signedIn);
        }
        _expectDialog(then['dialog'] as Json?);
        _expectPage(app, then['page'] as Json?);

        // The app remembers that it is asking for as long as it runs, so a
        // question left open would keep the next case quiet.
        if (then['dialog'] != null) {
          await tester.tap(find.text('Not now'));
          await tester.pumpAndSettle();
          _expectDialog(null);
        }
      },
    );
  });

  testWidgets("a network's own page in place of the answer doesn't sign anyone "
      'out', (tester) async {
    await withApp(
      tester,
      startUp: false,
      secureStorage: {'user_token': 'FAKE-TOKEN'},
      (app) async {
        app.http.mock.onGet(
          'https://id.twitch.tv/oauth2/validate',
          (server) => server.reply(
            200,
            '<html></html>',
            headers: {
              Headers.contentTypeHeader: ['text/html'],
            },
          ),
        );
        app.auth.init().ignore();
        // Longer than the app keeps trying.
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(seconds: 1));
        }

        expect(app.phone.secureStorage.values['user_token'], 'FAKE-TOKEN');
        // It would go on trying after the test.
        await tester.pumpThrough(app.auth.logout());
      },
    );
  });
}

const _titles = ['Twitch ended your login', 'Frosty needs your permission'];

void _expectDialog(Json? dialog) {
  if (dialog == null) {
    expect(find.text('Not now'), findsNothing);
    for (final title in _titles) {
      expect(find.text(title), findsNothing);
    }
    return;
  }
  // Exactly one, so two questions on top of each other fail too.
  expect(find.text('Not now'), findsOneWidget);
  expect(find.text(dialog['title'] as String), findsOneWidget);
  expect(find.text(dialog['message'] as String), findsOneWidget);
  for (final button in dialog['buttons'] as List) {
    expect(find.text(button as String), findsOneWidget);
  }
}

void _expectPage(TestApp app, Json? page) {
  final opened = app.phone.webViews.all;
  if (page == null) {
    expect(opened, isEmpty);
    return;
  }
  expect(find.text(page['title'] as String), findsOneWidget);
  final address = opened.single.loaded.single;
  expect(address.host, 'id.twitch.tv');
  expect(address.queryParameters['scope']!.split(' '), page['asksFor']);
}

void _answerSigningIn(TestApp app, List<dynamic>? permissions) {
  final answers = {
    'https://id.twitch.tv/oauth2/validate': {
      if (permissions != null) 'user_id': '9001',
      'scopes': permissions,
    },
    'https://api.twitch.tv/helix/users': reply([
      userJson(id: '9001', name: 'Willow'),
    ]),
    'https://api.twitch.tv/helix/users/blocks': reply([]),
    'https://api.twitch.tv/helix/moderation/channels': reply([]),
  };
  answers.forEach((url, answer) {
    app.http.mock.onGet(url, (server) => server.reply(200, answer));
  });
}

class _SameAnswer implements HttpClientAdapter {
  _SameAnswer(this._status, {this.validPermissions});

  final int _status;

  /// What Twitch says the sign-in may do, while it still works.
  final List<dynamic>? validPermissions;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (validPermissions != null && options.uri.path == '/oauth2/validate') {
      return ResponseBody.fromString(
        jsonEncode({'user_id': '9001', 'scopes': validPermissions}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    return ResponseBody.fromString('', _status);
  }

  @override
  void close({bool force = false}) {}
}

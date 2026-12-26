import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/apis/base_api_client.dart' show ServerException;
import 'package:frosty/screens/channel/channel.dart';
import 'package:frosty/screens/home/home.dart';
import 'package:frosty/screens/onboarding/onboarding_intro.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:frosty/widgets/frosty_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'screens/settings/stores/fake_twitch.dart';
import 'support/cases.dart';
import 'support/test_app.dart';
import 'whole_app.dart';

/// Someone who has used the app before, so nothing covers the home page.
const _usedBefore = {'first_run': false, 'last_shown_version': '5.2.0'};

void main() {
  runWidgetCases('sign-in/starting', (tester, c) async {
    final given = c.given as Map<String, dynamic>;
    await withApp(
      tester,
      startUp: false,
      secureStorage: Map.from(given['saved'] as Map),
      preferences: {
        'last_shown_version': '5.2.0',
        ...Map.from(given['preferences'] as Map),
      },
      (app) async {
        final twitch = FakeTwitch(
          app.http,
          accounts: given['tokens'] as Map<String, dynamic>? ?? {},
          live: given['live'] as List? ?? [],
        )..offline = given['network'] == 'offline';
        twitch.slow.addAll(Map.from(given['slow'] as Map? ?? {}));
        twitch.failing.addAll(Map.from(given['failing'] as Map? ?? {}));
        app.phone.secureStorage.failing = given['storage'] == 'locked';

        final whole = await startWholeApp(tester, app, twitch);
        for (final step in c.when) {
          switch (step as Map<String, dynamic>) {
            case {'after': final num seconds}:
              await tester.pump(
                Duration(milliseconds: (seconds * 1000).round()),
              );
            case {'network': 'is back'}:
              twitch.offline = false;
            case {'pull': 'the list down'}:
              await tester.drag(
                find.byType(CustomScrollView).first,
                const Offset(0, 400),
              );
              // The drag, the wait for it to snap back, and the loading.
              for (var i = 0; i < 5; i++) {
                await tester.pump(const Duration(milliseconds: 300));
              }
            default:
              throw ArgumentError('Unknown step $step');
          }
          await tester.pump(Duration.zero);
          await tester.pump(Duration.zero);
        }

        final then = c.then as Map<String, dynamic>;
        switch (then['shows']) {
          case 'first run':
            expect(find.byType(OnboardingIntro), findsOneWidget);
          case 'home':
            expect(find.byType(Home), findsOneWidget);
          case 'nothing':
            expect(whole.isOpen, isFalse);
          default:
            fail('Unknown screen "${then['shows']}"');
        }
        final prefs = await SharedPreferences.getInstance();
        for (final check in then.keys) {
          final expected = then[check];
          switch (check) {
            case 'shows':
              break;
            case 'signedIn':
              expect(whole.auth.isLoggedIn, expected);
            case 'saved':
              expect(app.phone.secureStorage.values, expected);
            case 'asked':
              expect(twitch.asked, expected);
            case 'names':
              for (final name in expected as List) {
                expect(find.text(name as String), findsOneWidget);
              }
            case 'dialog':
              expect(
                find.byType(FrostyDialog),
                expected == null ? findsNothing : findsOneWidget,
              );
            case 'crashLabels':
              expect({
                ...app.phone.firebase.keys,
                'user': app.phone.firebase.userId,
              }, expected);
            case 'dark':
              final theme = Theme.of(tester.element(find.byType(Home)));
              expect(theme.brightness == Brightness.dark, expected);
            case 'keeps':
              (expected as Map).forEach(
                (key, value) => expect(prefs.get(key as String), value),
              );
            case 'drops':
              expect(
                (c.given['preferences'] as Map).keys,
                containsAll(expected as List),
                reason: 'only what was there can go',
              );
              expect(prefs.getKeys().intersection({...expected}), <String>{});
            default:
              fail('Unknown check "$check"');
          }
        }

        // Lets an answer that is still on its way arrive before the end.
        await tester.pump(const Duration(minutes: 11));
        await tester.pump(Duration.zero);
        expect(whole.isOpen, isTrue);
        // Someone offline is tried again until Twitch answers.
        twitch.slow.clear();
        twitch.failing.clear();
        await tester.pumpThrough(whole.auth.logout());
        await tester.pump(const Duration(minutes: 11));
      },
    );
  });

  runWidgetCases('sign-in/links', (tester, c) async {
    final given = c.given as Map<String, dynamic>;
    await withApp(
      tester,
      startUp: false,
      secureStorage: {'default_token': 'FAKE-GUEST'},
      preferences: _usedBefore,
      (app) async {
        final twitch = FakeTwitch(
          app.http,
          accounts: {'FAKE-GUEST': <String, dynamic>{}},
          channels: given['channels'] as Map<String, dynamic>,
        );
        final startedFrom = given['startedFrom'] as String?;
        app.phone.links
          ..startedFrom = startedFrom
          ..noBrowser = given['browser'] == 'missing';
        await startWholeApp(tester, app, twitch);
        twitch.offline = given['network'] == 'offline';

        Future<void> open() async {
          // A channel keeps moving, so it never settles.
          for (var i = 0; i < 5; i++) {
            // Something on the home page usually moves, like a new thumbnail.
            if (given['screen'] != 'still') tester.binding.scheduleFrame();
            await tester.pump(const Duration(milliseconds: 200));
          }
        }

        if (startedFrom == null) await tester.pumpAndSettle();
        await open();
        for (final step in c.when) {
          app.phone.links.tapLink(step['link'] as String);
          await open();
        }

        expect([
          for (final channel in tester.widgetList<VideoChat>(
            find.byType(VideoChat, skipOffstage: false),
          ))
            {
              'login': channel.userLogin,
              'name': channel.userName,
              'id': channel.userId,
            },
        ], c.then['opens']);
        if (c.then['message'] case final String message) {
          expect(find.text(message), findsOneWidget);
          app.phone.links.noBrowser = false;
          await tester.tap(find.byIcon(Icons.open_in_browser_rounded));
          await tester.pump();
          expect(app.phone.links.opened.single.url, c.when.single['link']);
        } else {
          expect(find.byType(SnackBar), findsNothing);
          expect(
            [for (final link in app.phone.links.opened) link.url],
            [?c.then['browser']],
          );
        }
      },
    );
  });

  testWidgets('a link opened after the login has ended shows only the dialog', (
    tester,
  ) async {
    await withApp(
      tester,
      startUp: false,
      secureStorage: {
        'default_token': 'FAKE-GUEST',
        'user_token': 'FAKE-WILLOW',
      },
      preferences: _usedBefore,
      (app) async {
        final twitch = FakeTwitch(
          app.http,
          accounts: {
            'FAKE-GUEST': <String, dynamic>{},
            'FAKE-WILLOW': {
              'id': '9001',
              'name': 'Willow',
              'permissions': <String>[],
            },
          },
          channels: {'rowan': 'Rowan'},
        );
        final whole = await startWholeApp(tester, app, twitch);
        await tester.pumpAndSettle();
        expect(whole.auth.isLoggedIn, isTrue);

        twitch.revoke('FAKE-WILLOW');
        app.phone.links.tapLink('https://www.twitch.tv/rowan');
        await tester.pumpAndSettle();
        expect(find.text('Twitch ended your login'), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
      },
    );
  });

  runWidgetCases('sign-in/crashes', (tester, c) async {
    final error = _errors[c.given['error']]!;
    await withApp(
      tester,
      startUp: false,
      secureStorage: {'default_token': 'FAKE-GUEST'},
      (app) async {
        final whole = await startWholeApp(
          tester,
          app,
          FakeTwitch(app.http, accounts: {'FAKE-GUEST': <String, dynamic>{}}),
        );
        final reports = app.phone.firebase.errors;
        String outcome() => reports.single.fatal ? 'crash' : 'logged';

        reports.clear();
        whole.onDrawingError(FlutterErrorDetails(exception: error));
        await tester.pump();
        expect(outcome(), c.then['whileDrawing']);

        reports.clear();
        // True tells the phone not to close the app.
        expect(whole.onBackgroundError(error, StackTrace.empty), isTrue);
        await tester.pump();
        expect(outcome(), c.then['inTheBackground']);
        expect(reports.single.reason, '${error.runtimeType}');
      },
    );
  });

  testWidgets('a changed setting shows and is saved right away', (
    tester,
  ) async {
    await withApp(
      tester,
      startUp: false,
      secureStorage: {'default_token': 'FAKE-GUEST'},
      preferences: _usedBefore,
      (app) async {
        final whole = await startWholeApp(
          tester,
          app,
          FakeTwitch(app.http, accounts: {'FAKE-GUEST': <String, dynamic>{}}),
        );
        whole.settings
          ..themeType = ThemeType.dark
          ..mutedWords = ['mud'];
        await tester.pumpAndSettle();

        expect(
          Theme.of(tester.element(find.byType(Home))).brightness,
          Brightness.dark,
        );
        final prefs = await SharedPreferences.getInstance();
        final saved = jsonDecode(prefs.getString('settings')!) as Map;
        expect(saved['themeType'], 'dark');
        expect(saved['mutedWords'], ['mud']);
      },
    );
  });

  testWidgets('dragging a setting saves it a few times and not every frame', (
    tester,
  ) async {
    await withApp(
      tester,
      startUp: false,
      secureStorage: {'default_token': 'FAKE-GUEST'},
      preferences: _usedBefore,
      (app) async {
        final whole = await startWholeApp(
          tester,
          app,
          FakeTwitch(app.http, accounts: {'FAKE-GUEST': <String, dynamic>{}}),
        );
        await tester.pump(const Duration(seconds: 1));

        final prefs = await SharedPreferences.getInstance();
        double saved() =>
            (jsonDecode(prefs.getString('settings')!) as Map)['chatWidth']
                as double;
        final widths = {saved()};
        for (var frame = 1; frame <= 60; frame++) {
          whole.settings.chatWidth = 0.2 + frame / 1000;
          await tester.pump(const Duration(microseconds: 16667));
          widths.add(saved());
        }
        // It was saved before the drag too.
        expect(widths.length - 1, lessThanOrEqualTo(3));

        await tester.pump(const Duration(milliseconds: 500));
        expect(saved(), 0.26);
      },
    );
  });

  testWidgets('the system theme is followed until one is picked', (
    tester,
  ) async {
    await withApp(
      tester,
      startUp: false,
      secureStorage: {'default_token': 'FAKE-GUEST'},
      preferences: _usedBefore,
      (app) async {
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        final whole = await startWholeApp(
          tester,
          app,
          FakeTwitch(app.http, accounts: {'FAKE-GUEST': <String, dynamic>{}}),
        );
        Brightness shown() =>
            Theme.of(tester.element(find.byType(Home))).brightness;

        await tester.pumpAndSettle();
        expect(shown(), Brightness.dark);
        whole.settings.themeType = ThemeType.light;
        await tester.pumpAndSettle();
        expect(shown(), Brightness.light);
      },
    );
  });

  testWidgets('a version run by a developer reports nothing', (tester) async {
    await withApp(
      tester,
      startUp: false,
      secureStorage: {'default_token': 'FAKE-GUEST'},
      preferences: _usedBefore,
      (app) async {
        await startWholeApp(
          tester,
          app,
          FakeTwitch(app.http, accounts: {'FAKE-GUEST': <String, dynamic>{}}),
        );
        expect(app.phone.firebase.collecting, {
          'crashlytics': false,
          'analytics': false,
          'performance': false,
        });
      },
    );
  });
}

final _errors = <String, Object>{
  'no connection': const SocketException('FAKE-ERROR'),
  'broken reply': const HttpException('FAKE-ERROR'),
  'dropped chat connection': WebSocketChannelException('FAKE-ERROR'),
  'refused request': const ServerException('FAKE-ERROR', 500),
  'missing phone feature': MissingPluginException('FAKE-ERROR'),
  'missing picture': NetworkImageLoadException(
    statusCode: 404,
    uri: Uri.parse('https://example.com/1.png'),
  ),
  'request that took too long': DioException.connectionTimeout(
    timeout: const Duration(seconds: 8),
    requestOptions: RequestOptions(),
  ),
  'unhandled error answer': DioException.badResponse(
    statusCode: 500,
    requestOptions: RequestOptions(),
    response: Response<void>(requestOptions: RequestOptions()),
  ),
  'mistake in the app': StateError('FAKE-ERROR'),
  'too big for the screen': FlutterError(
    'A RenderFlex overflowed by 12 pixels on the right.',
  ),
};

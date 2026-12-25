import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/settings/settings.dart';
import 'package:frosty/widgets/accent_color_picker_dialog.dart';
import 'package:frosty/widgets/accent_color_setting.dart';
import 'package:frosty/widgets/frosty_cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/cases.dart';
import '../../support/fake_phone.dart';
import '../../support/records.dart';
import '../../support/status_bar.dart';
import '../../support/test_app.dart';
import 'settings_pages.dart';

void main() {
  runWidgetCases('settings/links', (tester, c) async {
    await withApp(tester, settings: Json.from(c.given['saved']), (app) async {
      await openPage(app, c.given['page'], size: const Size(390, 12000));
      for (final step in c.when) {
        final button = find.byTooltip(step['tap']);
        await (button.evaluate().isNotEmpty
            ? tester.tap(button)
            : tester.tapOnText(find.textRange.ofSubstring(step['tap'])));
      }
      final link = app.phone.links.opened.single;
      expect(link.url, c.then['url']);
      expect(link.inApp, c.then['insideTheApp']);
    });
  });

  group('the settings screen', () {
    for (final page in ['General', 'Video', 'Chat', 'Release notes']) {
      testWidgets('$page opens, and back returns to the settings', (
        tester,
      ) async {
        await withApp(tester, (app) async {
          await openPage(app, page);
          expect(find.text('Settings'), findsNothing);
          expect(find.widgetWithText(AppBar, page), findsOneWidget);

          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
          expect(find.text('Settings'), findsOneWidget);
        });
      });
    }

    testWidgets('back leaves it', (tester) async {
      await withApp(tester, (app) async {
        await app.show(const Text('Home'));
        final home = tester.element(find.text('Home'));
        unawaited(
          Navigator.of(home).push(
            MaterialPageRoute<void>(
              builder: (_) => Settings(settingsStore: app.settings),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Home'), findsNothing);

        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(find.text('Home'), findsOneWidget);
      });
    });

    testWidgets('the version is the installed one', (tester) async {
      await withApp(tester, (app) async {
        fakePackageInfo(version: '7.1.3', buildNumber: '812');
        await openPage(app, 'Settings');
        await tester.tap(find.text('v7.1.3 (812)'));
        expect(
          app.phone.links.opened.single.url,
          'https://github.com/tommyxchow/frosty/releases/tag/v7.1.3',
        );
      });
    });

    testWidgets('a change made on a page is there when it is opened again', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        await openPage(app, 'Chat');
        await tester.tap(find.text('Autocomplete'));
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tapRow(tester, 'Chat');
        expect(tester.widget<Switch>(switchOf('Autocomplete')).value, isFalse);
      });
    });
  });

  group('settings that change what else is shown', () {
    testWidgets('turning the video player off and on hides and shows the '
        'choice of player, and keeps it', (tester) async {
      await withApp(tester, (app) async {
        await openPage(app, 'Video');
        await tester.tap(find.text("Use Frosty's player"));
        await tester.tap(find.text('Show video player'));
        await tester.pumpAndSettle();
        expect(find.text("Use Frosty's player"), findsNothing);

        await tester.tap(find.text('Show video player'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<Switch>(switchOf("Use Frosty's player")).value,
          isFalse,
        );
      });
    });

    testWidgets('turning auto-sync on and off hides and shows the chat delay, '
        'and keeps it', (tester) async {
      await withApp(tester, settings: {'chatDelay': 7.0}, (app) async {
        await openPage(app, 'Chat');
        await tester.tap(find.text('Match chat delay to the video'));
        await tester.pumpAndSettle();
        expect(find.text('Chat delay'), findsNothing);

        await tester.tap(find.text('Match chat delay to the video'));
        await tester.pumpAndSettle();
        expect(find.text('7 seconds'), findsOneWidget);
      });
    });

    group('remembering chat tabs', () {
      final tab = {
        'channelId': '1001',
        'channelLogin': 'rowan',
        'displayName': 'Rowan',
      };
      Future<Json> tapFrom(
        WidgetTester tester, {
        required bool remembered,
      }) async {
        late Json changed;
        await withApp(
          tester,
          settings: {
            'persistChatTabs': remembered,
            'secondaryTabs': [tab],
          },
          (app) async {
            await openPage(app, 'Chat');
            changed = await changesFrom(
              app,
              () => tester.tap(find.text('Remember chat tabs')),
            );
          },
        );
        return changed;
      }

      testWidgets('turned off, forgets the saved ones', (tester) async {
        expect(await tapFrom(tester, remembered: true), {
          'persistChatTabs': false,
          'secondaryTabs': <Object>[],
        });
      });

      testWidgets('turned on, keeps them', (tester) async {
        expect(await tapFrom(tester, remembered: false), {
          'persistChatTabs': true,
        });
      });
    });

    testWidgets('the size preview opens and follows the sliders', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        await openPage(app, 'Chat');
        final sample = find.text("Hello, here's a text preview.");
        expect(sample, findsNothing);
        await tester.tap(find.text('Preview'));
        await tester.pumpAndSettle();

        // The sizes grow with the settings. How far doesn't matter here.
        for (final row in ['Font size', 'Message scale']) {
          final before = tester.getSize(sample).height;
          await tester.drag(
            find.descendant(of: sliderRow(row), matching: find.byType(Slider)),
            const Offset(1000, 0),
          );
          await tester.pumpAndSettle();
          expect(tester.getSize(sample).height, greaterThan(before));
        }
        final other = find.text(
          'And another one without an emote, for the spacing.',
        );
        double gap() =>
            tester.getTopLeft(other).dy - tester.getBottomLeft(sample).dy;
        final before = gap();
        await tester.drag(
          find.descendant(
            of: sliderRow('Message spacing'),
            matching: find.byType(Slider),
          ),
          const Offset(1000, 0),
        );
        await tester.pumpAndSettle();
        expect(gap(), greaterThan(before));

        final [badge, emote] = [
          for (final i in [0, 1]) find.byType(FrostyCachedNetworkImage).at(i),
        ];
        for (final (row, image) in [
          ('Badge scale', badge),
          ('Emote scale', emote),
        ]) {
          final before = tester.getSize(image).height;
          await tester.drag(
            find.descendant(of: sliderRow(row), matching: find.byType(Slider)),
            const Offset(1000, 0),
          );
          await tester.pumpAndSettle();
          expect(tester.getSize(image).height, greaterThan(before));
        }
      });
    });
  });

  group('sharing crash logs and analytics', () {
    testWidgets('each tap tells crash reports, analytics and performance', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        await openPage(app, 'Settings');
        final row = find.text('Share crash logs and analytics');
        for (final share in [false, true]) {
          await tester.tap(row);
          await tester.pumpAndSettle();
          expect(app.phone.firebase.collecting, {
            'crashlytics': share,
            'analytics': share,
            'performance': share,
          });
        }
      });
    });

    testWidgets('a reset turns the switch on and tells them too', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        await openPage(app, 'Settings');
        await tester.tap(find.text('Share crash logs and analytics'));
        await tester.pumpAndSettle();
        await tapRow(tester, 'Reset all settings');
        await tester.tap(find.text('Reset'));
        await tester.pumpAndSettle();

        final row = switchOf('Share crash logs and analytics');
        expect(tester.widget<Switch>(row).value, isTrue);
        expect(app.phone.firebase.collecting, {
          'crashlytics': true,
          'analytics': true,
          'performance': true,
        });
      });
    });
  });

  for (final page in ['Settings', 'General', 'Release notes']) {
    testWidgets('the clock and battery stay readable on $page when the phone '
        'turns dark', (tester) async {
      await withApp(tester, (app) async {
        await openPage(app, page);
        await expectReadableStatusBar(tester);
      });
    });
  }

  runWidgetCases('settings/reset', (tester, c) async {
    final saved = Json.from(c.given['saved']);
    final after = Json.from(c.then['saved']);
    await withApp(tester, settings: saved, (app) async {
      expect(savedSettings(app), saved);
      // A setting that starts at its default would pass without being reset.
      expect({...after.keys}.difference({...changes(saved, after).keys}), {
        'nativePlayerV52Migrated',
      });
      await openPage(app, 'Settings');
      await tapRow(tester, 'Reset all settings');
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(savedSettings(app), after);
    });
  });

  group('resetting the settings', () {
    const changed = {
      'showVideo': false,
      'mutedWords': ['apples'],
    };
    const question = 'Reset all settings?';

    testWidgets('it asks first, and says so for 4 seconds when done', (
      tester,
    ) async {
      await withApp(tester, settings: changed, (app) async {
        await openPage(app, 'Settings');
        await tapRow(tester, 'Reset all settings');
        expect(find.text(question), findsOneWidget);
        expect(app.settings.showVideo, isFalse, reason: 'It only asks so far');

        await tester.tap(find.text('Reset'));
        await tester.pumpAndSettle();
        expect(find.text(question), findsNothing);
        expect(app.settings.showVideo, isTrue);
        expect(app.phone.system.haptics, ['heavyImpact']);

        expect(find.text('All settings reset'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 3900));
        expect(find.text('All settings reset'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(find.text('All settings reset'), findsNothing);
      });
    });

    for (final (how, leave) in [
      ('cancelling', (WidgetTester t) => t.tap(find.text('Cancel'))),
      ('tapping outside', (WidgetTester t) => t.tapAt(const Offset(5, 5))),
    ]) {
      testWidgets('$how changes nothing', (tester) async {
        await withApp(tester, settings: changed, (app) async {
          await openPage(app, 'Settings');
          final change = await changesFrom(app, () async {
            await tapRow(tester, 'Reset all settings');
            await leave(tester);
          });
          expect(change, isEmpty);
          expect(find.text(question), findsNothing);
          expect(find.text('All settings reset'), findsNothing);
        });
      });
    }

    testWidgets('the message can be closed early', (tester) async {
      await withApp(tester, (app) async {
        await openPage(app, 'Settings');
        await tapRow(tester, 'Reset all settings');
        await tester.tap(find.text('Reset'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.text('All settings reset'), findsNothing);
      });
    });
  });

  group('the accent color', () {
    Future<void> openPicker(
      TestApp app, {
      Size size = longPhone,
      double textScale = 1,
    }) async {
      await openPage(app, 'General', size: size, textScale: textScale);
      await app.tester.tap(find.byType(CircleAvatar));
      await app.tester.pumpAndSettle();
      expect(find.byType(AccentColorPickerDialog), findsOneWidget);
    }

    testWidgets(
      'the saved color is on the row, and the picker starts from it',
      (tester) async {
        await withApp(tester, settings: {'accentColor': 0xff00aa55}, (
          app,
        ) async {
          await openPicker(app);
          expect(
            tester
                .widget<CircleAvatar>(find.byType(CircleAvatar))
                .backgroundColor,
            const Color(0xff00aa55),
          );
          expect(
            tester.widget<ColorPicker>(find.byType(ColorPicker)).pickerColor,
            const Color(0xff00aa55),
          );
        });
      },
    );

    testWidgets('Random picks a solid color right away', (tester) async {
      await withApp(tester, (app) async {
        await openPicker(app);
        final change = await changesFrom(
          app,
          () => tester.tap(find.text('Random')),
        );
        expect(change.keys, ['accentColor']);
        expect(change['accentColor'] >> 24, 0xff);
        expect(app.phone.system.haptics, ['lightImpact']);

        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        expect(find.byType(AccentColorPickerDialog), findsNothing);
        expect(app.settings.accentColor, change['accentColor']);
      });
    });

    testWidgets('Reset goes back to the color of a new install right away', (
      tester,
    ) async {
      await withApp(tester, settings: {'accentColor': 0xff00aa55}, (app) async {
        await openPicker(app);
        final change = await changesFrom(
          app,
          () => tester.tap(find.text('Reset')),
        );
        expect(change, {'accentColor': 0xff9146ff});
        expect(app.phone.system.haptics, ['lightImpact']);
        await tester.pump();
        expect(
          tester.widget<ColorPicker>(find.byType(ColorPicker)).pickerColor,
          const Color(0xff9146ff),
        );
      });
    });

    testWidgets('Cancel after Reset keeps the color from before', (
      tester,
    ) async {
      await withApp(tester, settings: {'accentColor': 0xff00aa55}, (app) async {
        await openPicker(app);
        await tester.tap(find.text('Reset'));
        await tester.pump();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.byType(AccentColorPickerDialog), findsNothing);
        expect(app.settings.accentColor, 0xff00aa55);
      });
    });

    for (final (width, textScale) in [
      (390.0, 1.0),
      (375.0, 1.0),
      (360.0, 1.0),
      (320.0, 1.0),
      (320.0, 2.0),
      (390.0, 3.1),
    ]) {
      testWidgets('on a phone $width wide with text ${textScale}x as large, no '
          'button breaks its word', (tester) async {
        await withApp(tester, (app) async {
          await openPicker(app, size: Size(width, 844), textScale: textScale);
          for (final word in ['Random', 'Reset']) {
            final lines = tester
                .renderObject<RenderParagraph>(find.text(word))
                .getBoxesForSelection(
                  TextSelection(baseOffset: 0, extentOffset: word.length),
                );
            expect(lines, hasLength(1), reason: word);
          }
        });
      });
    }

    testWidgets('touching the color area picks a solid color right away', (
      tester,
    ) async {
      await withApp(tester, (app) async {
        await openPicker(app);
        final change = await changesFrom(
          app,
          () => tester.tap(find.byType(ColorPickerArea)),
        );
        expect(change.keys, ['accentColor']);
        expect(change['accentColor'] >> 24, 0xff);
      });
    });

    testWidgets('Cancel goes back to the color from before', (tester) async {
      await withApp(tester, settings: {'accentColor': 0xff00aa55}, (app) async {
        // The whole app, because a new color rebuilds it, the picker included.
        await app.showWholeApp();
        final navigator = tester.state<NavigatorState>(find.byType(Navigator));
        navigator
            .push(
              MaterialPageRoute<void>(
                builder: (context) => Scaffold(
                  body: AccentColorSetting(settingsStore: app.settings),
                ),
              ),
            )
            .ignore();
        Future<void> wait() async {
          for (var i = 0; i < 5; i++) {
            await tester.pump(const Duration(milliseconds: 200));
          }
        }

        await wait();
        await tester.tap(find.byType(CircleAvatar));
        await wait();
        await tester.tap(find.text('Random'));
        await wait();
        expect(app.settings.accentColor, isNot(0xff00aa55));

        await tester.tap(find.text('Cancel'));
        await wait();
        expect(find.byType(AccentColorPickerDialog), findsNothing);
        expect(app.settings.accentColor, 0xff00aa55);
      });
    });
  });
}

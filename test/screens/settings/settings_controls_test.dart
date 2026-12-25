import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:frosty/screens/settings/widgets/settings_list_select.dart';
import 'package:frosty/widgets/section_header.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/cases.dart';
import '../../support/records.dart';
import '../../support/test_app.dart';
import 'settings_pages.dart';

void main() {
  runWidgetCases('settings/pages', (tester, c) async {
    await withApp(tester, settings: Json.from(c.given['saved']), (app) async {
      await openPage(app, c.given['page']);

      final sections = c.then['sections'] as List;
      expect(find.byType(SectionHeader), findsNWidgets(sections.length));
      var above = double.negativeInfinity;
      void expectNext(String text) {
        final top = tester.getTopLeft(find.text(text)).dy;
        expect(top, greaterThan(above), reason: '"$text" is out of order');
        above = top;
      }

      var rows = 0;
      for (final section in sections) {
        expectNext(section['title']);
        for (final row in section['rows'] as List) {
          rows++;
          expectNext(row['title']);
          if (row['description'] case final String description) {
            expect(
              find.descendant(
                of: find.widgetWithText(ListTile, row['title']),
                matching: find.byWidgetPredicate(
                  (text) =>
                      text is RichText &&
                      text.text.toPlainText().trim() == description,
                ),
              ),
              findsOneWidget,
              reason: 'the description of "${row['title']}"',
            );
          }
        }
      }
      expect(find.byType(ListTile), findsNWidgets(rows));
    });
  });

  runWidgetCases('settings/switches', (tester, c) async {
    await withApp(tester, settings: Json.from(c.given['saved']), (app) async {
      final row = c.given['row'] as String;
      await openPage(app, c.given['page']);
      String shown() =>
          tester.widget<Switch>(switchOf(row)).value ? 'on' : 'off';

      final seen = [shown()];
      final saves = <Json>[];
      for (final _ in c.when) {
        saves.add(await changesFrom(app, () => tester.tap(find.text(row))));
        seen.add(shown());
      }
      expect(seen, c.then['shown']);
      expect(saves, c.then['saves']);
      expect(app.phone.system.haptics, [
        for (final _ in c.when) 'selectionClick',
      ]);
    });
  });

  runWidgetCases('settings/choices', (tester, c) async {
    await withApp(tester, settings: Json.from(c.given['saved']), (app) async {
      final options = (c.given['options'] as List).cast<String>();
      await openPage(app, c.given['page']);
      final control = find.ancestor(
        of: find.text(options.last),
        matching: find.byType(SegmentedButton<String>),
      );
      String chosen() =>
          tester.widget<SegmentedButton<String>>(control).selected.single;

      expect([
        for (final segment
            in tester.widget<SegmentedButton<String>>(control).segments)
          segment.value,
      ], options);
      expect(chosen(), c.then['chosen']);

      final saves = <Json>[];
      for (final option in c.when) {
        saves.add(await changesFrom(app, () => tester.tap(find.text(option))));
        expect(chosen(), option);
      }
      expect(saves, c.then['saves']);
    });
  });

  runWidgetCases('settings/slider_labels', (tester, c) async {
    await withApp(tester, settings: Json.from(c.given['saved']), (app) async {
      await openPage(app, 'Chat');
      expect(
        find.descendant(
          of: sliderRow(c.given['row']),
          matching: find.text(c.then['shown']),
        ),
        findsOneWidget,
      );
    });
  });

  runWidgetCases('settings/sliders', (tester, c) async {
    await withApp(tester, settings: Json.from(c.given['saved']), (app) async {
      await openPage(app, c.given['page']);
      final setting = c.then['setting'] as String;
      final row = sliderRow(c.given['row']);
      final slider = find.descendant(of: row, matching: find.byType(Slider));

      void expectAt(dynamic at) {
        expect(savedSettings(app)[setting], closeTo(at['value'], 0.0001));
        expect(tester.widget<Slider>(slider).value, closeTo(at['value'], 1e-4));
        expect(
          find.descendant(of: row, matching: find.text(at['shown'])),
          findsOneWidget,
        );
      }

      Future<void> act(String what) async {
        switch (what) {
          case 'drag to the start':
            await tester.drag(slider, const Offset(-1000, 0));
          case 'drag to the end':
            await tester.drag(slider, const Offset(1000, 0));
          case 'one step up':
            stepSlider(tester, slider, SemanticsAction.increase);
          case 'one step down':
            stepSlider(tester, slider, SemanticsAction.decrease);
          default:
            throw ArgumentError(what);
        }
        await tester.pumpAndSettle();
      }

      expectAt(c.then['opens']);
      final before = savedSettings(app);
      for (final (index, what) in c.when.indexed) {
        await act(what);
        expectAt(c.then['steps'][index]);
      }
      expect(changes(before, savedSettings(app)).keys, [setting]);
    });
  });

  testWidgets('a slider clicks on each new step after the first touch', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await openPage(app, 'Chat');
      final slider = find.descendant(
        of: sliderRow('Font size'),
        matching: find.byType(Slider),
      );
      final clicks = app.phone.system.haptics;

      final finger = await tester.startGesture(tester.getCenter(slider));
      await tester.pump(const Duration(seconds: 1));
      expect(clicks, isEmpty);
      final start = app.settings.fontSize;
      for (final steps in [1, 2]) {
        for (var i = 0; i < 100 && app.settings.fontSize < start + steps; i++) {
          await finger.moveBy(const Offset(1, 0));
        }
        expect(app.settings.fontSize, start + steps);
        expect(clicks, List.filled(steps, 'selectionClick'));
      }
      await finger.up();
      await tester.pumpAndSettle();
    });
  });

  for (final bold in [false, true]) {
    testWidgets('a choice never ends in dots, whatever the phone and text size'
        '${bold ? ', with bold text' : ''}', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(boldText: bold);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await withApp(tester, (app) async {
        final sets = [themeNames, timestampNames, landscapeCutoutNames];
        for (final width in [300.0, 320.0, 340.0, 360.0, 390.0, 430.0]) {
          for (final textScale in [1.0, 1.15, 1.3, 1.6, 2.0, 3.1]) {
            for (var selected = 0; selected < 4; selected++) {
              await app.show(
                Scaffold(
                  body: ListView(
                    children: [
                      for (final options in sets)
                        SettingsListSelect(
                          selectedOption: options[selected % options.length],
                          options: options,
                          onChanged: (_) {},
                        ),
                    ],
                  ),
                ),
                size: Size(width, 2000),
                textScale: textScale,
              );
              await tester.pumpAndSettle();
              expect(
                [
                  for (final text in tester.renderObjectList<RenderParagraph>(
                    find.byType(RichText),
                  ))
                    if (text.didExceedMaxLines) text.text.toPlainText(),
                ],
                isEmpty,
                reason: '$width wide, text $textScale, choice $selected',
              );
            }
          }
        }
      });
    });
  }

  testWidgets('choices stay side by side with a check mark when they fit', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await openPage(app, 'Chat', size: const Size(430, 4000));
      final buttons = tester.widgetList<SegmentedButton<String>>(
        find.byType(SegmentedButton<String>),
      );
      expect(buttons, hasLength(2));
      for (final button in buttons) {
        expect(button.direction, Axis.horizontal);
        expect(button.showSelectedIcon, isTrue);
      }
    });
  });
}

/// Moves [slider] by exactly one step, the way a screen reader does.
void stepSlider(WidgetTester tester, Finder slider, SemanticsAction step) {
  final box = tester.getRect(slider);
  tester.semantics.performAction(
    find.semantics.byPredicate(
      (node) =>
          node.getSemanticsData().hasAction(step) &&
          box.contains(_centerOf(node)),
    ),
    step,
  );
}

/// The middle of [node] on the screen.
Offset _centerOf(SemanticsNode node) {
  var center = node.rect.center;
  for (SemanticsNode? n = node; n != null; n = n.parent) {
    final transform = n.transform;
    if (transform != null) {
      center = MatrixUtils.transformPoint(transform, center);
    }
  }
  return center;
}

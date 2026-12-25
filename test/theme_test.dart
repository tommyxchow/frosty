import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/theme.dart';
import 'package:frosty/utils/context_extensions.dart';
import 'package:frosty/widgets/section_header.dart';
import 'package:material_ui/material_ui.dart';

import 'support/cases.dart';

double _contrast(Color text, Color background) {
  final a = Color.alphaBlend(text, background).computeLuminance();
  final b = background.computeLuminance();
  return (max(a, b) + 0.05) / (min(a, b) + 0.05);
}

/// The hard ones: no color at all, and colors that vanish on one background.
const _accents = [
  Color(0xff9146ff),
  Colors.black,
  Colors.white,
  Color(0xffffff00),
  Color(0xff000080),
];

/// Each kind of text a settings page has.
class _SettingsText extends StatelessWidget {
  const _SettingsText();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        const SectionHeader('section title'),
        const ListTile(
          title: Text('setting name'),
          subtitle: Text('setting description'),
        ),
        Text('link', style: TextStyle(color: context.colorScheme.primary)),
      ],
    ),
  );
}

void main() {
  runWidgetCases('settings/readable_text', (tester, c) async {
    final dark = c.given['dark'] as bool;
    final text = c.given['text'] as String;
    for (final accent in _accents) {
      final themes = FrostyThemes(colorSchemeSeed: accent);
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? themes.dark : themes.light,
          home: const _SettingsText(),
        ),
      );
      await tester.pumpAndSettle();
      final shown = find.text(text == 'section title' ? 'SECTION TITLE' : text);
      final contrast = _contrast(
        tester.renderObject<RenderParagraph>(shown).text.style!.color!,
        Theme.of(tester.element(shown)).scaffoldBackgroundColor,
      );
      expect(contrast >= 4.5, c.then['readable'], reason: '$accent: $contrast');
    }
  });

  testWidgets('switching between light and dark keeps every chat mode color', (
    tester,
  ) async {
    const themes = FrostyThemes(colorSchemeSeed: Color(0xff9146ff));
    late FrostyColors colors;
    Future<void> show(ThemeMode mode) => tester.pumpWidget(
      MaterialApp(
        theme: themes.light,
        darkTheme: themes.dark,
        themeMode: mode,
        home: Builder(
          builder: (context) {
            colors = context.frostyColors;
            return const SizedBox();
          },
        ),
      ),
    );
    List<Color> all() => [
      colors.highlightedMessage,
      colors.emoteOnly,
      colors.followersOnly,
      colors.slowMode,
      colors.subOnly,
      colors.uniqueMode,
      colors.overlayOnSurface,
    ];

    await show(ThemeMode.light);
    final light = all();
    await show(ThemeMode.dark);
    // Partway through the change, each one is on its own way from light to dark.
    await tester.pump(const Duration(milliseconds: 50));
    final between = all();
    await tester.pumpAndSettle();
    final dark = all();
    for (final (index, color) in between.indexed) {
      for (final channel in [
        (Color c) => c.r,
        (Color c) => c.g,
        (Color c) => c.b,
      ]) {
        final ends = [channel(light[index]), channel(dark[index])]..sort();
        expect(
          channel(color),
          inInclusiveRange(ends.first - 0.01, ends.last + 0.01),
        );
      }
    }
  });
}

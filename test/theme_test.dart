import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'screens/settings/settings_pages.dart';
import 'support/cases.dart';
import 'support/test_app.dart';

/// The hard ones: no color at all, and colors that vanish on one background.
const _accents = [0xff9146ff, 0xff000000, 0xffffffff, 0xffffff00, 0xff000080];

double _contrast(Color text, Color background) {
  final a = Color.alphaBlend(text, background).computeLuminance();
  final b = background.computeLuminance();
  return (max(a, b) + 0.05) / (min(a, b) + 0.05);
}

/// The color of [part], which can be one piece of a longer text.
Color _colorOf(WidgetTester tester, String part) {
  final text = tester.renderObject<RenderParagraph>(
    find.textContaining(part, findRichText: true),
  );
  Color? color;
  void look(InlineSpan span, Color? inherited) {
    if (span is! TextSpan) return;
    final own = span.style?.color ?? inherited;
    if (span.text?.contains(part) ?? false) color = own;
    span.children?.forEach((child) => look(child, own));
  }

  look(text.text, null);
  return color!;
}

void main() {
  runWidgetCases('settings/readable_text', (tester, c) async {
    final text = c.given['text'] as String;
    for (final accent in _accents) {
      await withApp(tester, settings: {'accentColor': accent}, (app) async {
        await openPage(app, c.given['page'], dark: c.given['dark']);
        final contrast = _contrast(
          _colorOf(tester, text),
          Theme.of(
            tester.element(find.byType(Scaffold).last),
          ).scaffoldBackgroundColor,
        );
        expect(
          contrast >= 4.5,
          c.then['readable'],
          reason: '${Color(accent)}: $contrast',
        );
      });
    }
  });
}

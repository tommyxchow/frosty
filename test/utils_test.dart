import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/utils.dart';
import 'package:frosty/utils/context_extensions.dart';
import 'package:material_ui/material_ui.dart';

import 'support/cases.dart';
import 'support/test_app.dart';

void main() {
  runCases('format/names_by_language', (c) {
    expect(
      getReadableName(c.given['displayName'], c.given['login']),
      c.then['shown'],
    );
  });

  runCases('format/lengths_of_time', (c) {
    expect(describeSeconds(c.given['seconds']), c.then['shown']);
  });

  runWidgetCases('format/readable_colors', (tester, c) async {
    await withApp(tester, (app) async {
      late Color shown;
      late Color page;
      await app.show(
        Builder(
          builder: (context) {
            page = Theme.of(context).scaffoldBackgroundColor;
            shown = adjustChatNameColor(context, _color(c.given['color']));
            return const SizedBox();
          },
        ),
        dark: c.given['page'] == 'dark',
      );
      expect(_hex(shown), c.then['shown']);
      expect(_contrast(shown, page), greaterThanOrEqualTo(4.5));
    });
  });

  runWidgetCases('format/chat_mode_colors', (tester, c) async {
    await withApp(tester, (app) async {
      await app.show(const Scaffold(), dark: c.given['page'] == 'dark');
      final colors = tester.element(find.byType(Scaffold)).frostyColors;
      expect({
        'emotes only': _hex(colors.emoteOnly),
        'followers only': _hex(colors.followersOnly),
        'slow': _hex(colors.slowMode),
        'subscribers only': _hex(colors.subOnly),
        'no repeated messages': _hex(colors.uniqueMode),
      }, c.then);
    });
  });
}

Color _color(String hex) =>
    Color(0xff000000 | int.parse(hex.substring(1), radix: 16));

String _hex(Color color) {
  final rgb = color.toARGB32() & 0xffffff;
  return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

/// How well [a] reads on [b], from 1 to 21, as the web's accessibility rules
/// (WCAG) define it.
double _contrast(Color a, Color b) {
  final [darker, lighter] = [a.computeLuminance(), b.computeLuminance()]
    ..sort();
  return (lighter + 0.05) / (darker + 0.05);
}

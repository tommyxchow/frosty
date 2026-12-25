import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/cases.dart';
import '../../support/test_app.dart';
import 'settings_pages.dart';

/// What is opened from a page, by the row that opens it.
const _openedFrom = {
  'Muted keywords': 'Chat',
  'Reset settings': 'Settings',
  'Accent color': 'General',
};

void main() {
  runWidgetCases('settings/fit', (tester, c) async {
    await withApp(
      tester,
      settings: {
        'chatDelay': 30.0,
        'mutedWords': ['a keyword long enough to need more than one line'],
      },
      (app) async {
        final [width, height] = (c.given['screen'] as List).cast<int>();
        final screen = Size(width.toDouble(), height.toDouble());
        final open = c.given['open'] as String;
        final page = _openedFrom[open];

        var cutOff = await _collectCutOff(
          () => openPage(
            app,
            page ?? open,
            // A page scrolls, so all of it is laid out at once. What opens on
            // top of one has to fit the screen as it is.
            size: page == null ? Size(screen.width, 12000) : screen,
            textScale: (c.given['textScale'] as num).toDouble(),
            rightToLeft: c.given['rightToLeft'],
          ),
        );
        var behind = const <String>[];
        if (page != null) {
          await _collectCutOff(() => scrollToRow(tester, open));
          behind = _shortened(tester);
          cutOff = await _collectCutOff(() async {
            await tester.tap(
              open == 'Accent color'
                  ? find.byType(CircleAvatar)
                  : find.text(open),
            );
            await tester.pumpAndSettle();
          });
        }
        expect(cutOff, c.then['cutOff']);
        expect([
          for (final text in _shortened(tester))
            if (!behind.contains(text)) text,
        ], c.then['shortened']);
      },
    );
  });
}

/// The rows that run off the side of the screen while [act] runs, each by its
/// first text.
Future<List<String>> _collectCutOff(Future<void> Function() act) async {
  final cutOff = <String>{};
  final report = FlutterError.onError;
  FlutterError.onError = (details) {
    if (!details.exceptionAsString().contains('overflowed')) {
      report?.call(details);
      return;
    }
    for (final info
        in details.informationCollector?.call() ?? const <DiagnosticsNode>[]) {
      if (info.value case final RenderFlex row) cutOff.add(_firstText(row));
    }
  };
  try {
    await act();
  } finally {
    FlutterError.onError = report;
  }
  return cutOff.toList();
}

String _firstText(RenderObject object) {
  if (object is RenderParagraph) return object.text.toPlainText();
  var found = '';
  object.visitChildren((child) {
    if (found.isEmpty) found = _firstText(child);
  });
  return found;
}

/// The texts that end in dots because they don't fit.
List<String> _shortened(WidgetTester tester) => [
  for (final text in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  ))
    if (text.didExceedMaxLines) text.text.toPlainText(),
];

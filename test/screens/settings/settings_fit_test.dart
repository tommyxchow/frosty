import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/cases.dart';
import '../../support/test_app.dart';
import 'settings_pages.dart';

/// What is opened from a page, by the row that opens it.
const _openedFrom = {
  'Muted words': 'Chat',
  'Reset all settings': 'Settings',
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
            size: screen,
            textScale: (c.given['textScale'] as num).toDouble(),
            rightToLeft: c.given['rightToLeft'],
          ),
        );
        var behind = const <String>[];
        var shortened = <String>{};
        if (page == null) {
          cutOff = {
            ...cutOff,
            ...await _collectCutOff(() async {
              shortened = await _readToTheEnd(tester);
            }),
          };
        } else {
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
          shortened = {..._shortened(tester)}..removeAll(behind);
        }
        expect(cutOff, unorderedEquals(c.then['cutOff'] as List));
        expect(shortened, unorderedEquals(c.then['shortened'] as List));
      },
    );
  });
}

/// Scrolls through a whole page and returns every shortened text on the way.
Future<Set<String>> _readToTheEnd(WidgetTester tester) async {
  final position = tester
      .state<ScrollableState>(find.byType(Scrollable).first)
      .position;
  position.jumpTo(0);
  await tester.pumpAndSettle();
  final shortened = {..._shortened(tester)};
  while (position.pixels < position.maxScrollExtent) {
    final next = position.pixels + position.viewportDimension * 0.8;
    position.jumpTo(next.clamp(0, position.maxScrollExtent));
    await tester.pumpAndSettle();
    shortened.addAll(_shortened(tester));
  }
  return shortened;
}

/// The rows that run off the side of the screen while [act] runs, each by its
/// first text.
Future<Set<String>> _collectCutOff(Future<void> Function() act) async {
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
  return cutOff;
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

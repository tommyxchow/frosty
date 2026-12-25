/// Opens the settings pages the way a person does, for the tests beside this.
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/settings/settings.dart';
import 'package:frosty/screens/settings/widgets/settings_list_slider.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/records.dart';
import '../../support/test_app.dart';

/// Tall enough that a whole page is laid out at once, with no scrolling.
const longPhone = Size(390, 4000);

/// Shows the settings screen, then taps its way to [page]: `General`, `Video`,
/// `Chat` or `Release notes`. `Settings` is the screen itself.
Future<void> openPage(
  TestApp app,
  String page, {
  Size size = longPhone,
  bool dark = false,
  double textScale = 1,
  bool rightToLeft = false,
}) async {
  // Loaded once per app start, so an earlier test's notes would still be there.
  rootBundle.evict('assets/release-notes.md');
  await app.show(
    _WithRowFont(child: Settings(settingsStore: app.settings)),
    size: size,
    dark: dark,
    textScale: textScale,
    rightToLeft: rightToLeft,
  );
  await app.tester.pumpAndSettle();
  if (page != 'Settings') await tapRow(app.tester, page);
}

Future<void> tapRow(WidgetTester tester, String title) async {
  await scrollToRow(tester, title);
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
}

/// Brings the row called [title] to the middle of the screen.
Future<void> scrollToRow(WidgetTester tester, String title) async {
  final row = find.text(title);
  await tester.scrollUntilVisible(
    row,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
  await tester.pumpAndSettle();
}

/// Rows are written in the phone's own font, which a test draws as wide
/// squares. The app's font is close to it in width, so it stands in.
class _WithRowFont extends StatelessWidget {
  const _WithRowFont({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = theme.listTileTheme;
    return Theme(
      data: theme.copyWith(
        listTileTheme: rows.copyWith(
          titleTextStyle: rows.titleTextStyle?.copyWith(fontFamily: 'Inter'),
          subtitleTextStyle: rows.subtitleTextStyle?.copyWith(
            fontFamily: 'Inter',
          ),
        ),
      ),
      // Pages opened from here have to be inside the theme too.
      child: Navigator(
        onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => child),
      ),
    );
  }
}

/// The settings as they would be saved right now.
Json savedSettings(TestApp app) => jsonDecode(jsonEncode(app.settings)) as Json;

/// What differs in [after].
Json changes(Json before, Json after) => {
  for (final MapEntry(:key, :value) in after.entries)
    if (jsonEncode(value) != jsonEncode(before[key])) key: value,
};

/// Does [act] and returns the saved settings it changed.
Future<Json> changesFrom(TestApp app, Future<void> Function() act) async {
  final before = savedSettings(app);
  await act();
  await app.tester.pumpAndSettle();
  return changes(before, savedSettings(app));
}

/// The switch in the row called [title].
Finder switchOf(String title) => find.descendant(
  of: find.ancestor(of: find.text(title), matching: find.byType(ListTile)),
  matching: find.byType(Switch),
);

/// The row called [title], when it has a slider.
Finder sliderRow(String title) => find.ancestor(
  of: find.text(title),
  matching: find.byType(SettingsListSlider),
);

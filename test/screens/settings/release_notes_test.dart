import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/test_app.dart';
import 'settings_pages.dart';

// On its own because it replaces how Flutter's tests load files, and there is
// no way to put that back for a test that runs after.
void main() {
  group('the release notes', () {
    /// Holds the notes back until the returned file is completed.
    Completer<ByteData?> holdNotes() {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final file = Completer<ByteData?>();
      messenger.setMockMessageHandler('flutter/assets', (_) => file.future);
      return file;
    }

    final notes = ByteData.sublistView(
      utf8.encode('## v9.9.9\n\n- Added a tree.\n- Fixed a leaf.'),
    );

    testWidgets('show the notes that ship with the app', (tester) async {
      await withApp(tester, (app) async {
        final file = holdNotes();
        await openPage(app, 'Release notes');
        expect(find.text('v9.9.9'), findsNothing);

        file.complete(notes);
        await tester.pumpAndSettle();
        expect(find.text('v9.9.9'), findsOneWidget);
        expect(find.text('Added a tree.'), findsOneWidget);
        expect(find.text('Fixed a leaf.'), findsOneWidget);
      });
    });

    testWidgets('end clear of the navigation bar', (tester) async {
      await withApp(tester, (app) async {
        final file = holdNotes();
        tester.showNavigationBar();
        await openPage(app, 'Release notes', size: phonePortrait);
        file.complete(
          ByteData.sublistView(
            utf8.encode(
              [for (var i = 1; i <= 90; i++) '- Leaf $i.'].join('\n'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.expectLastClearOfNavigationBar(
          find.text('Leaf 90.'),
          list: find.byType(Markdown),
        );
      });
    });

    testWidgets('can be left before they load', (tester) async {
      await withApp(tester, (app) async {
        final errors = <Object>[];
        final file = holdNotes();
        await runZonedGuarded(
          () => openPage(app, 'Release notes'),
          (error, _) => errors.add(error),
        );
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(errors, isEmpty);

        file.complete(notes);
        await tester.pumpAndSettle();
        expect(errors, isEmpty);
        expect(find.text('Settings'), findsOneWidget);
      });
    });
  });
}

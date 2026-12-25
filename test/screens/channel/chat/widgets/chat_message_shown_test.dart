import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../chat_screen.dart';

void main() {
  runWidgetCases('chat-screen/messages', (tester, c) async {
    final given = c.given as Json;
    tester.platformDispatcher.alwaysUse24HourFormatTestValue =
        given['phoneUses24Hours'] == true;
    addTearDown(tester.platformDispatcher.clearAlwaysUse24HourTestValue);
    final sentAt = given['sentAt'] == null
        ? ''
        : '${DateTime.parse(given['sentAt']).millisecondsSinceEpoch}';

    await withChat(
      tester,
      settings: given['settings'] ?? const {},
      signedIn: given['signedIn'] != false,
      blocked: [
        for (final String login in given['blocked'] ?? const [])
          {'user_id': '1001', 'user_login': login, 'display_name': login},
      ],
      answers: (app) {
        answerEmotes(app, given['emotes'] ?? const {});
        answerBadges(app, given['badges'] ?? const {});
      },
      (screen) async {
        final before = screen.messages.length;
        await screen.receive([
          for (final String line in given['lines'])
            line.replaceAll('{sentAt}', sentAt),
        ]);

        final shown = screen.messageFinders.skip(
          given['replaces'] == true ? 0 : before,
        );
        expect({
          'shown': [for (final message in shown) ...linesIn(message)],
          'highlighted': shown.any(isHighlighted),
        }, c.then);
      },
    );
  });

  const icons = {
    'star': Icons.star_rounded,
    'prime': Icons.workspace_premium_rounded,
    'gift': Icons.card_giftcard_rounded,
    'people': Icons.people_rounded,
    'megaphone': Icons.campaign_rounded,
  };

  runWidgetCases('chat-screen/alerts', (tester, c) async {
    await withChat(tester, settings: c.given['settings'] ?? const {}, (
      screen,
    ) async {
      final before = screen.messages.length;
      await screen.receive([c.given['line']]);

      final alert = screen.messageFinders.skip(before);
      expect({
        'shown': [for (final row in alert) ...linesIn(row)],
        'icon': [
          for (final icon in [
            for (final row in alert)
              ...tester.widgetList<Icon>(
                find.descendant(of: row, matching: find.byType(Icon)),
              ),
          ])
            icons.entries
                .singleWhere(
                  (known) => known.value == icon.icon,
                  orElse: () => throw TestFailure('Unknown icon $icon'),
                )
                .key,
        ].singleOrNull,
        'highlighted': alert.any(isHighlighted),
      }, c.then);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/chat/details/chat_modes.dart';
import 'package:material_ui/material_ui.dart';

import '../chat_screen.dart';

void main() {
  runWidgetCases('chat-screen/modes', (tester, c) async {
    await withChat(tester, (screen) async {
      await screen.receive([
        for (final room in c.given['rooms'])
          '@$room;room-id=2002 :tmi.twitch.tv ROOMSTATE #mapletree',
      ]);
      await screen.tap(find.byTooltip('More'));
      expect(find.text('Reconnect'), findsOneWidget);
      expect({
        'shown': [
          for (final chip
              in find
                  .descendant(
                    of: find.byType(ChatModes),
                    matching: find.byType(Chip),
                  )
                  .evaluate())
            linesIn(find.byWidget(chip.widget)).join(' '),
        ],
      }, c.then);
    });
  });
}

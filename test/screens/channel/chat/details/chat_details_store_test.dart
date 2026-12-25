import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/chat/details/chat_details_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../support/test_app.dart';

void main() {
  testWidgets('the button back to the top shows only between the ends of the '
      'chatter list', (tester) async {
    await withApp(tester, (app) async {
      final details = ChatDetailsStore(
        twitchApi: app.twitchApi,
        channelName: 'mapletree',
      );
      app.onClose(details.dispose);
      await app.show(
        ListView(
          controller: details.scrollController,
          children: const [SizedBox(height: 5000)],
        ),
      );
      final list = details.scrollController;
      expect(details.showJumpButton, isFalse);

      list.jumpTo(300);
      expect(details.showJumpButton, isTrue);

      list.jumpTo(list.position.maxScrollExtent);
      expect(details.showJumpButton, isFalse);

      list.jumpTo(300);
      list.jumpTo(0);
      expect(details.showJumpButton, isFalse);
    });
  });
}

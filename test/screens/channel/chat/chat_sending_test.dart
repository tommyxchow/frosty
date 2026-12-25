import 'package:flutter_test/flutter_test.dart';

import '../../../support/cases.dart';
import 'chat_script.dart';

void main() {
  runChatCases('chat/sending');
  runChatCases('chat/replies');
  runChatCases('chat/after_a_rejection');
  runChatCases('chat/text_field');
  runChatCases('chat/typing');
  runChatCases('chat/emotes_in_text');
  runChatCases('chat/own_emotes');

  runWidgetCases('chat/rejections', (tester, c) async {
    for (final id in c.given['notices'] as List) {
      expect(
        await isRejection(tester, '$id'),
        c.then['rejected'],
        reason: '$id',
      );
    }
  });
}

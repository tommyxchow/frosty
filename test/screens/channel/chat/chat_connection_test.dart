import 'chat_script.dart';

void main() {
  runChatCases('chat/connecting', joined: false);
  runChatCases('chat/reconnecting');
  runChatCases('chat/coming_back');
  runChatCases('chat/leaving');
  runChatCases('chat/opening');
  runChatCases('chat/crash_reports');
  runChatCases('chat/joined_before', joined: false);
  runChatCases('chat/leaving_early', joined: false);
}

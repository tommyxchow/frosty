import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/theme.dart';
import 'package:frosty/widgets/chat_input/chat_text_field.dart';
import 'package:frosty/widgets/chat_input/emote_text_span_builder.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('chat accepts keyboard input only after connecting', (
    tester,
  ) async {
    final controller = TextEditingController();
    final focusNode = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focusNode.dispose);
    final sent = <String>[];

    Widget chat({required bool connected}) {
      return MaterialApp(
        builder: buildWithLegacyMaterial,
        theme: const FrostyThemes(colorSchemeSeed: Colors.blue).dark,
        home: Scaffold(
          body: ChatTextField(
            controller: controller,
            focusNode: focusNode,
            enabled: connected,
            hintText: connected ? 'Chat' : 'Connecting...',
            emotes: EmoteTextSpanBuilder(
              emoteToObject: const {},
              userEmoteToObject: const {},
              emoteSize: 24,
            ),
            onSubmitted: sent.add,
          ),
        ),
      );
    }

    await tester.pumpWidget(chat(connected: false));
    await tester.pumpAndSettle();
    expect(find.text('Connecting...'), findsOneWidget);
    await tester.tapAt(tester.getCenter(find.byType(ChatTextField)));
    await tester.pump();
    expect(focusNode.hasFocus, isFalse);

    await tester.pumpWidget(chat(connected: true));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ChatTextField));
    await tester.pump();
    expect(focusNode.hasFocus, isTrue);
    tester.testTextInput.enterText('hello');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    expect(sent, ['hello']);
  });
}

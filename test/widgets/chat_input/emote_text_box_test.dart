import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/emotes.dart';
import 'package:frosty/theme.dart';
import 'package:frosty/widgets/chat_input/chat_text_field.dart';
import 'package:frosty/widgets/chat_input/emote_text_span_builder.dart';
import 'package:frosty/widgets/frosty_cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

const _kappa = Emote(
  name: 'Kappa',
  zeroWidth: false,
  url: 'https://example.com/kappa.png',
  type: EmoteType.twitchGlobal,
);

void main() {
  late TextEditingController controller;
  late FocusNode focusNode;
  String? clipboard;

  setUp(() {
    controller = TextEditingController();
    focusNode = FocusNode();
    clipboard = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          switch (call.method) {
            case 'Clipboard.setData':
              clipboard = (call.arguments as Map)['text'] as String?;
            case 'Clipboard.getData':
              return {'text': clipboard};
            case 'Clipboard.hasStrings':
              return {'value': clipboard?.isNotEmpty ?? false};
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    controller.dispose();
    focusNode.dispose();
  });

  Future<void> open(WidgetTester tester, {String text = ''}) async {
    controller.text = text;
    await tester.pumpWidget(
      MaterialApp(
        builder: buildWithLegacyMaterial,
        theme: const FrostyThemes(colorSchemeSeed: Colors.blue).dark,
        home: Scaffold(
          body: Center(
            child: ChatTextField(
              controller: controller,
              focusNode: focusNode,
              enabled: true,
              hintText: 'Chat',
              emotes: EmoteTextSpanBuilder(
                emoteToObject: const {'Kappa': _kappa},
                userEmoteToObject: const {},
                emoteSize: 24,
              ),
              onSubmitted: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.tapAt(
      tester.getCenter(find.byType(ChatTextField)) + const Offset(200, 0),
    );
    // Two quick taps in a row would count as a double tap.
    await tester.pump(kDoubleTapTimeout);
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.longPressAt(
      tester.getTopLeft(find.byType(ChatTextField)) + const Offset(24, 24),
    );
    await tester.pumpAndSettle();
  }

  final phones = TargetPlatformVariant(const {
    TargetPlatform.android,
    TargetPlatform.iOS,
  });

  testWidgets('an emote name turns into its picture as it is typed', (
    tester,
  ) async {
    await open(tester);
    tester.testTextInput.enterText('hi Kapp');
    await tester.pump();
    expect(find.byType(FrostyCachedNetworkImage), findsNothing);

    tester.testTextInput.enterText('hi Kappa');
    await tester.pump();
    expect(find.byType(FrostyCachedNetworkImage), findsOneWidget);
    expect(controller.text, 'hi Kappa');
    expect(tester.takeException(), isNull);
  }, variant: phones);

  testWidgets('deleting into an emote takes the whole emote', (tester) async {
    await open(tester, text: 'hi Kappa');
    controller.selection = const TextSelection.collapsed(offset: 8);
    await tester.pump();

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'hi Kapp',
        selection: TextSelection.collapsed(offset: 7),
      ),
    );
    await tester.pump();
    expect(controller.text, 'hi ');
    expect(controller.selection, const TextSelection.collapsed(offset: 3));
  }, variant: phones);

  testWidgets('pasting puts the text at the cursor and shows its emotes', (
    tester,
  ) async {
    await open(tester, text: 'hello  world');
    clipboard = 'Kappa';
    await openMenu(tester);
    controller.selection = const TextSelection.collapsed(offset: 6);
    await tester.pump();
    await tester.tap(find.text('Paste'));
    await tester.pumpAndSettle();
    expect(controller.text, 'hello Kappa world');
    expect(controller.selection, const TextSelection.collapsed(offset: 11));
    expect(find.byType(FrostyCachedNetworkImage), findsOneWidget);
  }, variant: phones);

  testWidgets('selecting and copying keeps the emote names', (tester) async {
    await open(tester, text: 'hello Kappa');
    final hello =
        tester.getTopLeft(find.byType(ChatTextField)) + const Offset(24, 24);
    await tester.tapAt(hello);
    await tester.pump(kDoubleTapMinTime);
    await tester.tapAt(hello);
    await tester.pumpAndSettle();
    expect(
      controller.selection,
      const TextSelection(baseOffset: 0, extentOffset: 5),
      reason: 'a double tap selects the word under the finger',
    );

    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 11);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(clipboard, 'hello Kappa');
    expect(controller.text, 'hello Kappa');
  }, variant: phones);

  testWidgets('cutting takes the emote out of the text', (tester) async {
    await open(tester, text: 'hello Kappa');
    await openMenu(tester);
    controller.selection = const TextSelection(baseOffset: 5, extentOffset: 11);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cut'));
    await tester.pumpAndSettle();
    expect(clipboard, ' Kappa');
    expect(controller.text, 'hello');
    expect(find.byType(FrostyCachedNetworkImage), findsNothing);
  }, variant: phones);
}

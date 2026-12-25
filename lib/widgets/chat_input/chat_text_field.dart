import 'package:extended_text_field/extended_text_field.dart';
// The patched extended_text_field still takes Flutter's original decoration.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as legacy;
import 'package:flutter/services.dart';
import 'package:frosty/widgets/chat_input/emote_text_span_builder.dart';
import 'package:material_ui/material_ui.dart';

class ChatTextField extends StatelessWidget {
  const ChatTextField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.hintText,
    required this.emotes,
    required this.onSubmitted,
    this.prefixIcon,
    this.suffixIcon,
    this.maxLength,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final String hintText;
  final EmoteTextSpanBuilder emotes;
  final ValueChanged<String> onSubmitted;

  /// How many characters can be typed, or null for no limit.
  final int? maxLength;
  final Widget? prefixIcon;
  final Widget? suffixIcon;

  @override
  Widget build(BuildContext context) {
    // The compatibility bridge maps colors and text, but not input borders.
    final theme = Theme.of(context).inputDecorationTheme;
    return legacy.Material(
      type: legacy.MaterialType.transparency,
      child: ExtendedTextField(
        controller: controller,
        focusNode: focusNode,
        enabled: enabled,
        textInputAction: TextInputAction.send,
        minLines: 1,
        maxLines: 3,
        specialTextSpanBuilder: emotes,
        inputFormatters: [_LengthLimit(maxLength)],
        decoration: legacy.InputDecoration(
          contentPadding: theme.contentPadding,
          filled: theme.filled,
          fillColor: theme.fillColor,
          hintStyle: theme.hintStyle,
          border: _outline(theme.border),
          enabledBorder: _outline(theme.enabledBorder),
          disabledBorder: _outline(theme.disabledBorder),
          focusedBorder: _outline(theme.focusedBorder),
          prefixIcon: prefixIcon,
          suffixIcon: suffixIcon,
          hintMaxLines: 1,
          hintText: hintText,
        ),
        onSubmitted: onSubmitted,
        onTapOutside: (_) => focusNode.unfocus(),
      ),
    );
  }

  legacy.OutlineInputBorder? _outline(InputBorder? border) {
    if (border is! OutlineInputBorder) return null;
    return legacy.OutlineInputBorder(
      borderRadius: border.borderRadius,
      borderSide: border.borderSide,
    );
  }
}

/// Keeps typing within the limit. A text that is over it already, since emotes
/// from the menu don't count here, can only get shorter and keeps its end.
class _LengthLimit extends LengthLimitingTextInputFormatter {
  _LengthLimit(super.maxLength);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final length = oldValue.text.characters.length;
    if (length <= (maxLength ?? length)) {
      return super.formatEditUpdate(oldValue, newValue);
    }
    return newValue.text.characters.length <= length ? newValue : oldValue;
  }
}

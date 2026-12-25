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
        inputFormatters: [if (maxLength case final max?) _LengthLimit(max)],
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

/// Keeps typing within the limit, counted the way sending counts, so an emoji
/// can be more than one. A text that is over it already, since emotes from the
/// menu don't count here, can only get shorter and keeps its end.
class _LengthLimit extends TextInputFormatter {
  _LengthLimit(this.max);

  final int max;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final before = oldValue.text.runes.length;
    final length = newValue.text.runes.length;
    if (length <= max || length <= before) return newValue;
    // Cutting a word off while its letters are still being picked breaks the
    // keyboards that Flutter names here.
    if (newValue.isComposingRangeValid &&
        !newValue.composing.isCollapsed &&
        LengthLimitingTextInputFormatter.getDefaultMaxLengthEnforcement() ==
            MaxLengthEnforcement.truncateAfterCompositionEnds) {
      return newValue;
    }
    if (before > max || before == max && oldValue.selection.isCollapsed) {
      return oldValue;
    }

    // Fits what it can of what was typed or pasted, which ends at the cursor,
    // and never half an emoji.
    final cursor = newValue.selection.isValid
        ? newValue.selection.end
        : newValue.text.length;
    final after = newValue.text.substring(cursor);
    var total = after.runes.length;
    final kept = newValue.text
        .substring(0, cursor)
        .characters
        .takeWhile((character) => (total += character.runes.length) <= max)
        .string;
    return TextEditingValue(
      text: '$kept$after',
      selection: TextSelection.collapsed(offset: kept.length),
    );
  }
}

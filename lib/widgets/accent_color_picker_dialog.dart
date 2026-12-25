import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:frosty/widgets/frosty_dialog.dart';
import 'package:material_ui/material_ui.dart';

class AccentColorPickerDialog extends StatefulWidget {
  final Color initialColor;

  /// What Reset goes back to.
  final Color defaultColor;
  final ValueChanged<Color> onColorChanged;

  const AccentColorPickerDialog({
    super.key,
    required this.initialColor,
    required this.defaultColor,
    required this.onColorChanged,
  });

  @override
  State<AccentColorPickerDialog> createState() =>
      _AccentColorPickerDialogState();
}

class _AccentColorPickerDialogState extends State<AccentColorPickerDialog> {
  late Color currentColor;

  /// The color from before. A new color rebuilds the whole app, and
  /// [AccentColorPickerDialog.initialColor] is the new one from then on.
  late final Color _colorBefore;

  @override
  void initState() {
    super.initState();
    currentColor = widget.initialColor;
    _colorBefore = widget.initialColor;
  }

  void _generateRandomColor() {
    HapticFeedback.lightImpact();
    final random = Random();
    final newColor = Color.fromARGB(
      255,
      random.nextInt(256),
      random.nextInt(256),
      random.nextInt(256),
    );
    setState(() => currentColor = newColor);
    widget.onColorChanged(newColor);
  }

  void _resetColor() {
    HapticFeedback.lightImpact();
    setState(() => currentColor = widget.defaultColor);
    widget.onColorChanged(widget.defaultColor);
  }

  @override
  Widget build(BuildContext context) {
    // Narrow enough for both buttons to fit side by side on a small phone.
    final buttonStyle = FilledButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 12),
    );

    return FrostyDialog(
      title: 'Accent color',
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ColorPicker(
              pickerColor: currentColor,
              onColorChanged: (newColor) {
                setState(() => currentColor = newColor);
                widget.onColorChanged(newColor);
              },
              enableAlpha: false,
              pickerAreaBorderRadius: const BorderRadius.all(
                Radius.circular(8),
              ),
              labelTypes: const [],
            ),
            // Large text on a small phone puts one below the other.
            OverflowBar(
              alignment: MainAxisAlignment.center,
              overflowAlignment: OverflowBarAlignment.center,
              spacing: 8,
              overflowSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  style: buttonStyle,
                  icon: const Icon(Icons.casino_rounded),
                  onPressed: _generateRandomColor,
                  label: const Text('Random'),
                ),
                FilledButton.tonalIcon(
                  style: buttonStyle,
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: _resetColor,
                  label: const Text('Reset'),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            widget.onColorChanged(_colorBefore);
            Navigator.pop(context);
          },
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

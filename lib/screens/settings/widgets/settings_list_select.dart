import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// A custom-styled adaptive [ListTile] with options to select.
class SettingsListSelect extends StatelessWidget {
  final String? title;
  final String? subtitle;
  final String selectedOption;
  final List<String> options;
  final ValueChanged<String> onChanged;

  const SettingsListSelect({
    super.key,
    this.title,
    this.subtitle,
    required this.selectedOption,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: title != null ? Text(title!) : null,
      subtitle: Padding(
        padding: title != null
            ? const EdgeInsets.symmetric(vertical: 8)
            : EdgeInsets.zero,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final room = constraints.maxWidth / options.length;
            final widest = options
                .map((option) => _widthOf(context, option))
                .reduce(max);

            final stacked = widest + _padding > room;

            return SegmentedButton(
              style: stacked
                  // The usual round ends would cut into the first and last row.
                  ? SegmentedButton.styleFrom(
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.all(Radius.circular(20)),
                      ),
                    )
                  : const ButtonStyle(visualDensity: VisualDensity.compact),
              direction: stacked ? Axis.vertical : Axis.horizontal,
              // Better no check mark than a name that ends in dots. The color
              // shows which one is selected too.
              showSelectedIcon:
                  stacked ||
                  _widthOf(context, selectedOption) + _paddingWithIcon <= room,
              segments: options
                  .map(
                    (option) => ButtonSegment(
                      value: option,
                      label: Text(option, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              selected: {selectedOption},
              onSelectionChanged: (selection) => onChanged(selection.first),
            );
          },
        ),
      ),
    );
  }

  /// What a [SegmentedButton] puts around a label, without and with its check
  /// mark. Both shrink as text gets larger, so this is the most they take.
  static const _padding = 24.0;
  static const _paddingWithIcon = 54.0;

  double _widthOf(BuildContext context, String option) {
    final style = Theme.of(context).textTheme.labelLarge;
    final painter = TextPainter(
      text: TextSpan(
        text: option,
        // Text does the same when the phone is set to bold text.
        style: MediaQuery.boldTextOf(context)
            ? style?.copyWith(fontWeight: FontWeight.bold)
            : style,
      ),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}

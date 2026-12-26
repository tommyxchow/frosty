import 'package:material_ui/material_ui.dart';

/// Shows [name] above the button in [child] while a finger rests on it, and has a
/// screen reader say it. A [Tooltip] around a button alone leaves the button itself
/// without a name.
class NamedButton extends StatelessWidget {
  final String name;
  final Widget child;

  const NamedButton({super.key, required this.name, required this.child});

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Tooltip(message: name, preferBelow: false, child: child),
  );
}

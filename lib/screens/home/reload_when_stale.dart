import 'package:flutter/widgets.dart';

/// Reloads the list in [child] when someone looks at it again and it is old:
/// after the app, its tab or its page comes back, or the screen turns.
///
/// Further down than one screen the list stays as it is, since other rows would
/// take the place of the ones someone was looking at. It reloads once they are
/// back at the top.
class ReloadWhenStale extends StatefulWidget {
  final ScrollController? scrollController;

  /// Reloads the list if it is old enough.
  final VoidCallback reloadIfStale;

  /// Called each time someone stops scrolling.
  final VoidCallback onScrollEnd;

  final Widget child;

  /// Whether the list is the one on the screen, for a list next to others that
  /// someone swipes between. What hides a whole tab or page is noticed here.
  final bool isOpen;

  const ReloadWhenStale({
    super.key,
    required this.scrollController,
    required this.reloadIfStale,
    required this.onScrollEnd,
    required this.child,
  });

  @override
  State<ReloadWhenStale> createState() => _ReloadWhenStaleState();
}
    this.isOpen = true,

class _ReloadWhenStaleState extends State<ReloadWhenStale>
    with WidgetsBindingObserver {
  var _isOnScreen = false;
  var _waitsForTop = false;

  bool get _isNearTop =>
      widget.scrollController?.positions.every(
        (position) =>
            !position.hasPixels ||
            !position.hasViewportDimension ||
            position.pixels <= position.viewportDimension,
      ) ??
      true;

  void _look() {
    if (!_isOnScreen) return;

    _waitsForTop = !_isNearTop;
    if (!_waitsForTop) widget.reloadIfStale();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _look();
  }

  @override
  Widget build(BuildContext context) {
    // Both rebuild this when they change, but not the list, whose widget is
    // still the same.
    _isOnScreen =
        widget.isOpen &&
        Visibility.of(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _look();

    return NotificationListener<ScrollEndNotification>(
      onNotification: (_) {
        widget.onScrollEnd();
        if (_waitsForTop) _look();
        return false;
      },
      child: widget.child,
    );
  }
}

import 'package:frosty/screens/home/load_error.dart';
import 'package:material_ui/material_ui.dart';

/// What went wrong with a reload that nobody asked for, and since when the rows
/// that are still shown are there.
typedef FailedReload = ({String error, DateTime loadedAt});

/// Reloads the list in [child] when someone looks at it again and it is old:
/// after the app, its tab or its page comes back, or the screen turns.
///
/// Further down than one screen the list stays as it is, since other rows would
/// take the place of the ones someone was looking at. It reloads once they are
/// back at the top.
///
/// If the reload fails, a message says so once, since the old rows would look
/// like new ones.
class ReloadWhenStale extends StatefulWidget {
  final ScrollController? scrollController;

  /// Whether the list is the one on the screen, for a list next to others that
  /// someone swipes between. What hides a whole tab or page is noticed here.
  final bool isOpen;

  /// Reloads the list if it is old enough.
  final Future<FailedReload?> Function() reloadIfStale;

  /// Called each time someone stops scrolling.
  final VoidCallback onScrollEnd;

  final Widget child;

  const ReloadWhenStale({
    super.key,
    required this.scrollController,
    this.isOpen = true,
    required this.reloadIfStale,
    required this.onScrollEnd,
    required this.child,
  });

  @override
  State<ReloadWhenStale> createState() => _ReloadWhenStaleState();
}

class _ReloadWhenStaleState extends State<ReloadWhenStale>
    with WidgetsBindingObserver {
  var _isOnScreen = false;
  Orientation? _orientation;
  var _waitsForTop = false;

  /// Since when the rows were there that someone was told about.
  DateTime? _toldAbout;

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
    if (!_waitsForTop) _reloadIfStale();
  }

  Future<void> _reloadIfStale() async {
    final failed = await widget.reloadIfStale();
    if (failed == null || !mounted || !_isOnScreen) return;
    if (failed.loadedAt == _toldAbout) return;

    _toldAbout = failed.loadedAt;
    showLoadError(context, failed.error);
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
    // These rebuild this when they change, but not the list, whose widget is
    // still the same.
    final wasOnScreen = _isOnScreen;
    _isOnScreen =
        widget.isOpen &&
        Visibility.of(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    final before = _orientation;
    _orientation = MediaQuery.orientationOf(context);

    // Other rebuilds aren't a look. The keyboard causes one on every frame.
    if (!wasOnScreen || _orientation != before) _look();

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

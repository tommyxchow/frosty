import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A chat's list, with the newest message at the bottom and first in the list.
///
/// A reversed list counts from the bottom, so a message that gets taller there, like
/// when a moderator deletes it, pushes up everything above. While somebody is
/// [isReadingBack], this list moves down by as much, and the lines they read stay.
class SteadyListView extends ListView {
  final ValueGetter<bool> isReadingBack;

  SteadyListView.builder({
    super.key,
    required this.isReadingBack,
    required super.itemBuilder,
    super.findChildIndexCallback,
    super.itemCount,
    super.controller,
    super.padding,
    super.addAutomaticKeepAlives,
    super.scrollCacheExtent,
  }) : super.builder(reverse: true);

  @override
  Widget buildChildLayout(BuildContext context) => _SteadySliverList(
    delegate: childrenDelegate,
    isReadingBack: isReadingBack,
  );
}

class _SteadySliverList extends SliverList {
  final ValueGetter<bool> isReadingBack;

  const _SteadySliverList({
    required super.delegate,
    required this.isReadingBack,
  });

  @override
  RenderSliverList createRenderObject(BuildContext context) =>
      _RenderSteadySliverList(
        childManager: context as SliverMultiBoxAdaptorElement,
        isReadingBack: isReadingBack,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSteadySliverList renderObject,
  ) => renderObject.isReadingBack = isReadingBack;
}

class _RenderSteadySliverList extends RenderSliverList {
  ValueGetter<bool> isReadingBack;
  double? _width;

  _RenderSteadySliverList({
    required super.childManager,
    required this.isReadingBack,
  });

  /// The message at the top of what is on screen. Only what is newer than it can
  /// move it.
  RenderBox? get _oldestInView {
    final top = constraints.scrollOffset + constraints.remainingPaintExtent;
    var child = lastChild;
    while (child != null && (childScrollOffset(child) ?? top) >= top) {
      child = childBefore(child);
    }
    return child;
  }

  @override
  void performLayout() {
    // On its side everything wraps anew, and the list stays where it is.
    final hasSameWidth = _width == constraints.crossAxisExtent;
    _width = constraints.crossAxisExtent;
    final read = hasSameWidth && isReadingBack() ? _oldestInView : null;
    final before = read == null ? null : childScrollOffset(read);
    super.performLayout();
    if (before == null || geometry!.scrollOffsetCorrection != null) return;

    final after = read!.parent == this ? childScrollOffset(read) : null;
    if (after == null) return;
    var moved = after - before;
    // A long message shrinks once it's deleted. Following that all the way down
    // would end the reading back, so it stops short of the newest message.
    if (moved < 0) moved = min(0, max(moved, 1 - constraints.scrollOffset));
    if (moved.abs() < 0.01) return;
    // The list is laid out once more, from where this puts it.
    geometry = SliverGeometry(scrollOffsetCorrection: moved);
  }
}

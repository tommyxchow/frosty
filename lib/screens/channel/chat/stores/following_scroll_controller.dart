import 'package:flutter/widgets.dart';

/// Keeps "is this chat following the latest message" true to where its list is.
///
/// A list that comes on screen can be somewhere else than the one before it:
/// Android's small window draws a new one, and merging chats hands one list from
/// chat to chat. Nobody scrolled then, so nothing else would notice.
class FollowingScrollController extends ScrollController {
  FollowingScrollController({required this.isFollowing, required this.follow});

  final bool Function() isFollowing;
  final VoidCallback follow;

  @override
  void attach(ScrollPosition position) {
    super.attach(position);
    // The list is being built, and only knows where it is after that.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!positions.contains(position) || !position.hasPixels) return;
      final isAtLatest = position.pixels <= 0;
      if (isFollowing()) {
        if (!isAtLatest) position.jumpTo(0);
      } else if (isAtLatest) {
        follow();
      }
    });
  }
}

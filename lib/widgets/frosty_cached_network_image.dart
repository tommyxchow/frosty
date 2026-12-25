import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';
import 'package:frosty/cache_manager.dart';

/// A wrapper around [CachedNetworkImage] that adds custom defaults for Frosty.
class FrostyCachedNetworkImage extends StatefulWidget {
  final String imageUrl;
  final String? cacheKey;
  final double? width;
  final double? height;
  final Color? color;
  final BlendMode? colorBlendMode;
  final Widget Function(BuildContext, String)? placeholder;
  final bool useOldImageOnUrlChange;
  final bool useFade;
  final BoxFit? fit;

  /// Whether an image that failed is downloaded again the next time its parent
  /// is drawn, like when a list reloads. Not for chat, which is drawn again with
  /// every message.
  final bool retriesOnUpdate;

  const FrostyCachedNetworkImage({
    super.key,
    required this.imageUrl,
    this.cacheKey,
    this.width,
    this.height,
    this.color,
    this.colorBlendMode,
    this.placeholder,
    this.useFade = true,
    this.useOldImageOnUrlChange = false,
    this.fit,
    this.retriesOnUpdate = false,
  });

  @override
  State<FrostyCachedNetworkImage> createState() =>
      _FrostyCachedNetworkImageState();
}

class _FrostyCachedNetworkImageState extends State<FrostyCachedNetworkImage> {
  var _failed = false;
  var _attempt = 0;

  /// Whether an earlier image is likely still up in place of the failed one. A
  /// new attempt would take it down, so that waits for the next address.
  var _keepsOld = false;

  @override
  void didUpdateWidget(FrostyCachedNetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final isSame =
        (widget.cacheKey ?? widget.imageUrl) ==
        (oldWidget.cacheKey ?? oldWidget.imageUrl);
    if (!isSame) {
      _keepsOld = widget.useOldImageOnUrlChange && (_keepsOld || !_failed);
      _failed = false;
    } else if (_failed && !_keepsOld && widget.retriesOnUpdate) {
      _attempt++;
      _failed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return CachedNetworkImage(
      key: ValueKey(_attempt),
      imageUrl: widget.imageUrl,
      cacheKey: widget.cacheKey,
      width: widget.width,
      height: widget.height,
      color: widget.color,
      colorBlendMode: widget.colorBlendMode,
      placeholder: widget.placeholder,
      useOldImageOnUrlChange: widget.useOldImageOnUrlChange,
      fadeOutDuration: widget.useFade
          ? const Duration(milliseconds: 500)
          : Duration.zero,
      fadeInDuration: widget.useFade
          ? const Duration(milliseconds: 500)
          : Duration.zero,
      fadeInCurve: Curves.easeOut,
      fadeOutCurve: Curves.easeIn,
      fit: widget.fit,
      cacheManager: CustomCacheManager.instance,
      errorListener: widget.retriesOnUpdate ? (_) => _failed = true : null,
    );
  }
}

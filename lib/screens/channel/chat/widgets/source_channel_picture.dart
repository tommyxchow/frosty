import 'package:cached_network_image/cached_network_image.dart';
import 'package:frosty/cache_manager.dart';
import 'package:frosty/models/user.dart';
import 'package:material_ui/material_ui.dart';

/// The little round picture that says which channel a chat line is from.
class SourceChannelPicture extends StatelessWidget {
  final UserTwitch channel;

  /// Whether it is the channel that messages go to, which has a ring.
  final bool isCurrent;
  final double size;

  const SourceChannelPicture({
    super.key,
    required this.channel,
    required this.isCurrent,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      triggerMode: TooltipTriggerMode.tap,
      preferBelow: false,
      message: isCurrent
          ? 'Sent from ${channel.displayName} (current channel)'
          : 'Sent from ${channel.displayName}',
      child: CachedNetworkImage(
        cacheManager: CustomCacheManager.instance,
        imageUrl: channel.profileImageUrl,
        imageBuilder: (context, imageProvider) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: isCurrent
                ? Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 1.5,
                  )
                : null,
          ),
          child: Container(
            margin: isCurrent ? const EdgeInsets.all(1.5) : null,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              image: DecorationImage(image: imageProvider, fit: BoxFit.cover),
            ),
          ),
        ),
        placeholder: (context, url) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: isCurrent
                ? Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 1.5,
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

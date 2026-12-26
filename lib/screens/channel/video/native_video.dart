import 'package:better_native_video_player/better_native_video_player.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/screens/channel/video/native_video_store.dart';
import 'package:frosty/theme.dart';
import 'package:frosty/utils/context_extensions.dart';
import 'package:material_ui/material_ui.dart';

/// Native video player widget backed by AVPlayerViewController (iOS)
/// and ExoPlayer (Android).
class NativeVideo extends StatelessWidget {
  final NativeVideoStore nativeVideoStore;

  const NativeVideo({super.key, required this.nativeVideoStore});

  @override
  Widget build(BuildContext context) {
    return Observer(
      builder: (context) {
        final controller = nativeVideoStore.controller;
        final error = nativeVideoStore.error;

        final isOffline =
            !nativeVideoStore.loading &&
            nativeVideoStore.offlineChannelInfo != null &&
            error == null;
        final isAudioOnly = nativeVideoStore.isAudioOnlyMode && !isOffline;

        return ColoredBox(
          color: Colors.black,
          child: Stack(
            children: [
              if (controller != null && !isOffline)
                NativeVideoPlayer(
                  key: ObjectKey(controller),
                  controller: controller,
                ),
              if (controller != null &&
                  !nativeVideoStore.hasPlayedOnce &&
                  !isOffline)
                const ColoredBox(color: Colors.black, child: SizedBox.expand()),
              if (isOffline)
                const Center(
                  child: Icon(
                    Icons.tv_off_rounded,
                    color: Colors.white24,
                    size: 32,
                  ),
                ),
              if (isAudioOnly)
                const ColoredBox(color: Colors.black, child: SizedBox.expand()),
              if (error != null) ...[
                // The last picture can still be there, and as bright as white.
                ColoredBox(
                  color: Colors.black.withValues(alpha: 0.6),
                  child: const SizedBox.expand(),
                ),
                _BelowPlayButton(
                  error,
                  color: context.frostyColors.overlayOnSurface,
                  weight: FontWeight.w500,
                ),
              ] else if (isAudioOnly)
                const _BelowPlayButton('Audio Only', color: Colors.white60),
            ],
          ),
        );
      },
    );
  }
}

/// Words over the video. The play button lies over the middle of it, so nothing
/// belongs there.
class _BelowPlayButton extends StatelessWidget {
  final String text;
  final Color color;
  final FontWeight? weight;

  const _BelowPlayButton(this.text, {required this.color, this.weight});

  @override
  Widget build(BuildContext context) => Align(
    alignment: const Alignment(0, 0.3),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(32, 42, 32, 0),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 13,
          fontWeight: weight,
          height: 1.4,
          shadows: kOverlayShadow,
        ),
        textAlign: TextAlign.center,
      ),
    ),
  );
}

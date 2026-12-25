import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/screens/channel/chat/stores/chat_store.dart';
import 'package:frosty/screens/channel/chat/stores/chat_tabs_store.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_tabs.dart';
import 'package:frosty/screens/channel/video/native_video.dart';
import 'package:frosty/screens/channel/video/native_video_store.dart';
import 'package:frosty/screens/channel/video/stream_info_bar.dart';
import 'package:frosty/screens/channel/video/video.dart';
import 'package:frosty/screens/channel/video/video_overlay.dart';
import 'package:frosty/screens/channel/video/video_player_interface.dart';
import 'package:frosty/screens/channel/video/video_store.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:frosty/theme.dart';
import 'package:frosty/utils/context_extensions.dart';
import 'package:frosty/widgets/blurred_container.dart';
import 'package:frosty/widgets/draggable_divider.dart';
import 'package:frosty/widgets/frosty_notification.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_pip_mode/actions/pip_actions_layout.dart';
import 'package:simple_pip_mode/simple_pip.dart';

/// Creates a widget that shows the video stream (if live) and chat of the given user.
class VideoChat extends StatefulWidget {
  static const routeName = 'VideoChat';

  final String userId;
  final String userName;
  final String userLogin;

  const VideoChat({
    super.key,
    required this.userId,
    required this.userName,
    required this.userLogin,
    @visibleForTesting this.operatingSystem,
  });

  /// Which phone this runs on. Only tests pass it, since they run on neither.
  final String? operatingSystem;

  @override
  State<VideoChat> createState() => _VideoChatState();
}

class _VideoChatState extends State<VideoChat>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// The channels that are open, each on top of the one before it.
  static final _open = <_VideoChatState>[];

  late final String _operatingSystem =
      widget.operatingSystem ?? Platform.operatingSystem;
  late final bool _isAndroid = _operatingSystem == 'android';

  /// Whether the whole app is in Android's small window.
  bool _isInAndroidPip = false;

  /// Not every Android phone has it.
  bool _hasPictureInPicture = true;

  final _videoKey = GlobalKey();
  final _chatKey = GlobalKey();

  // PiP drag state — ValueNotifier avoids full widget rebuilds during drag.
  final _pipDragDistance = ValueNotifier<double>(0);
  bool _isPipDragging = false;
  bool _isInPipTriggerZone = false;

  /// Whether the viewer was writing when their finger landed on the video.
  bool _wasWriting = false;

  // Divider drag state for synchronizing animation
  bool _isDividerDragging = false;

  // Essential constants for good UX balance
  static const double _pipTriggerDistance = 80;
  static const double _pipMaxDragDistance = 150;

  // Animation controller for smooth spring-back
  late AnimationController _animationController;
  late Animation<double> _springBackAnimation;

  bool? _isImmersiveSystemUiEnabled;

  late final ChatTabsStore _chatTabsStore = ChatTabsStore(
    twitchApi: context.twitchApi,
    bttvApi: context.bttvApi,
    ffzApi: context.ffzApi,
    sevenTVApi: context.sevenTVApi,
    authStore: context.authStore,
    settingsStore: context.settingsStore,
    globalAssetsStore: context.globalAssetsStore,
    primaryChannelId: widget.userId,
    primaryChannelLogin: widget.userLogin,
    primaryDisplayName: widget.userName,
    // They wait like one with another channel on top. All of them, since the
    // timer closes the channels on top of this one too.
    stopVideo: () {
      for (final channel in _open) {
        channel._videoStore.setCovered(true);
      }
    },
  );

  late final VideoPlayerInterface _videoStore =
      context.settingsStore.useNativePlayer
      ? NativeVideoStore(
          userLogin: widget.userLogin,
          userId: widget.userId,
          displayName: widget.userName,
          twitchApi: context.twitchApi,
          twitchGqlApi: context.twitchGqlApi,
          authStore: context.authStore,
          settingsStore: context.settingsStore,
          operatingSystem: _operatingSystem,
        )
      : VideoStore(
          userLogin: widget.userLogin,
          userId: widget.userId,
          twitchApi: context.twitchApi,
          authStore: context.authStore,
          settingsStore: context.settingsStore,
          operatingSystem: _operatingSystem,
        );

  @override
  void initState() {
    super.initState();

    // Initialize animation controller for smooth drag interactions
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 250),
      vsync: this,
    );

    // Spring-back animation with smooth easing
    _springBackAnimation = Tween<double>(begin: 0, end: 0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOut),
    );

    // Drive the ValueNotifier from the spring-back animation so the
    // AnimatedBuilder rebuilds without a full setState.
    _animationController.addListener(() {
      _pipDragDistance.value = _springBackAnimation.value;
    });

    // Register as observer for app lifecycle events
    WidgetsBinding.instance.addObserver(this);

    _open.lastOrNull?._videoStore.setCovered(true);
    _open.add(this);
    if (_isAndroid) _listenToAndroidPip();
  }

  /// The channel on top of this one went away.
  void _uncover() {
    if (!mounted || _open.lastOrNull != this) return;
    if (_isAndroid) _listenToAndroidPip();
    _videoStore.setCovered(false);
    // It left the system bars shown.
    setState(() => _isImmersiveSystemUiEnabled = null);
  }

  /// Follows Android's small window. Android tells only the last one who asked,
  /// so a channel asks again when it comes back on top.
  Future<void> _listenToAndroidPip() async {
    final pip = SimplePip(
      onPipEntered: () => _handleAndroidPipChanged(true),
      onPipExited: () => _handleAndroidPipChanged(false),
      onPipAction: (_) => _videoStore.handlePausePlay(),
    );
    // Asking a phone without it for buttons closes the app on Android 7.
    if (!await SimplePip.isPipAvailable) {
      if (mounted) setState(() => _hasPictureInPicture = false);
      return;
    }
    await pip.setPipActionsLayout(PipActionsLayout.mediaOnlyPause);
    // The button still shows what the last channel did.
    if (!mounted || _open.lastOrNull != this) return;
    await pip.setIsPlaying(!_videoStore.paused);
  }

  void _handleAndroidPipChanged(bool isInPip) {
    if (!mounted) return;
    // Android shrinks everything, so a sheet or a menu would lie on the video.
    if (isInPip) {
      Navigator.of(context).popUntil((route) => route is! PopupRoute);
    }
    setState(() => _isInAndroidPip = isInPip);
    _videoStore.handleAndroidPipChanged(isInPip);

    // Making the window big again brings the app to the front first. Closing it
    // leaves the app in the background, where the sound would play on.
    final isClosed = switch (WidgetsBinding.instance.lifecycleState) {
      AppLifecycleState.hidden || AppLifecycleState.paused => true,
      _ => false,
    };
    if (!isInPip && isClosed) _videoStore.handleAndroidPipClosed();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    if (state == AppLifecycleState.resumed) {
      _videoStore.handleAppResume();
    }
  }

  void _handlePipDragStart(DragStartDetails details) {
    if (!_hasPictureInPicture ||
        _videoStore.isInPipMode ||
        _videoStore.paused ||
        _videoStore.loading) {
      return;
    }

    // Caught while it moves back, the video goes on from where it is.
    _animationController.stop();
    _isInPipTriggerZone = _pipDragDistance.value >= _pipTriggerDistance;
    setState(() {
      _isPipDragging = true;
    });
  }

  void _handlePipDragUpdate(DragUpdateDetails details) {
    if (!_isPipDragging) return;

    // Update the ValueNotifier directly — only the ListenableBuilder rebuilds,
    // not the entire channel scaffold.
    _pipDragDistance.value = (_pipDragDistance.value + details.delta.dy).clamp(
      0,
      _pipMaxDragDistance,
    );

    final wasInTriggerZone = _isInPipTriggerZone;
    _isInPipTriggerZone = _pipDragDistance.value >= _pipTriggerDistance;

    if (!wasInTriggerZone && _isInPipTriggerZone) {
      HapticFeedback.mediumImpact();
    } else if (wasInTriggerZone && !_isInPipTriggerZone) {
      HapticFeedback.lightImpact();
    }
  }

  void _handlePipDragEnd(DragEndDetails details) {
    if (!_isPipDragging) return;

    // The video can stop while it is pulled down. It has to go back all the
    // same.
    final canEnterPip =
        !_videoStore.isInPipMode && !_videoStore.paused && !_videoStore.loading;
    final velocity = details.velocity.pixelsPerSecond.dy;
    final shouldTriggerPip =
        canEnterPip &&
        (_pipDragDistance.value >= _pipTriggerDistance || velocity > 600);

    if (shouldTriggerPip) {
      HapticFeedback.mediumImpact();
      _videoStore.requestPictureInPicture();
      _resetDragState();
    } else {
      _animateSpringBack();
    }
  }

  void _handlePipDragCancel() {
    if (!mounted || !_isPipDragging) return;
    _animateSpringBack();
  }

  void _resetDragState() {
    _pipDragDistance.value = 0;
    _isInPipTriggerZone = false;
    setState(() {
      _isPipDragging = false;
    });
  }

  void _animateSpringBack() {
    _springBackAnimation = Tween<double>(begin: _pipDragDistance.value, end: 0)
        .animate(
          CurvedAnimation(parent: _animationController, curve: Curves.easeOut),
        );

    _animationController.reset();
    _animationController.forward().then((_) {
      _resetDragState();
    });
  }

  void _scheduleSystemUiModeSync({required bool immersive}) {
    if (_isImmersiveSystemUiEnabled == immersive) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isImmersiveSystemUiEnabled == immersive) return;

      _isImmersiveSystemUiEnabled = immersive;

      if (immersive) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } else {
        SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.manual,
          overlays: SystemUiOverlay.values,
        );
      }
    });
  }

  Widget _buildPipDragDetector({required Widget child}) => _PullDown(
    onStart: _handlePipDragStart,
    onUpdate: _handlePipDragUpdate,
    onEnd: _handlePipDragEnd,
    onCancel: _handlePipDragCancel,
    child: child,
  );

  /// Wraps a video widget with PiP swipe-down gesture handling.
  ///
  /// Provides visual feedback (translate + scale), haptic feedback,
  /// and an instructional overlay during the drag gesture.
  Widget _buildPipGestureWrapper({required Widget child, double? aspectRatio}) {
    final wrappedChild = aspectRatio != null
        ? AspectRatio(aspectRatio: aspectRatio, child: child)
        : child;

    // Listen to the ValueNotifier (drag) and AnimationController (spring-back)
    // so only this subtree rebuilds during the gesture — not the full scaffold.
    return ListenableBuilder(
      listenable: _pipDragDistance,
      child: wrappedChild,
      builder: (context, animatedChild) {
        final currentDragDistance = _pipDragDistance.value;

        final scaleFactor =
            1.0 - (currentDragDistance / _pipMaxDragDistance * 0.1);

        return Transform.translate(
          offset: Offset(0, currentDragDistance),
          child: Transform.scale(
            scale: scaleFactor.clamp(0.9, 1.0),
            child: Stack(
              children: [
                _buildPipDragDetector(child: animatedChild!),
                if (!_videoStore.isInPipMode)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: (_isPipDragging && currentDragDistance > 0)
                            ? 1.0
                            : 0.0,
                        duration: const Duration(milliseconds: 150),
                        curve: Curves.easeOut,
                        child: Container(
                          color: Colors.black.withValues(alpha: 0.4),
                          child: const Center(
                            child: Text(
                              'Swipe down to enter picture-in-picture',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The video is as wide as the screen when the chat is below it. Sideways that
  /// can leave the chat no room, on a phone or on a tablet with the keyboard
  /// open. The chat then gets two fifths of the height.
  double _videoWidthAboveChat(BoxConstraints space) {
    const minChatHeight = 80;
    final chatHeight = space.maxHeight - space.maxWidth * 9 / 16;
    return chatHeight >= minChatHeight
        ? space.maxWidth
        : space.maxHeight * 3 / 5 * 16 / 9;
  }

  /// Convenience getter for the currently active chat store.
  ChatStore get _chatStore => _chatTabsStore.activeChatStore;

  @override
  Widget build(BuildContext context) {
    final settingsStore = _chatTabsStore.settingsStore;

    final player = GestureDetector(
      onLongPress: _videoStore.handleToggleOverlay,
      child: _videoStore is NativeVideoStore
          ? NativeVideo(
              // GlobalKey so the native platform view is *reparented* (not
              // rebuilt) across the portrait↔landscape layout swap — without
              // it, rotating destroys and recreates the player, forcing a
              // reload. Mirrors the WebView Video below.
              key: _videoKey,
              nativeVideoStore: _videoStore,
            )
          : Video(key: _videoKey, videoStore: _videoStore as VideoStore),
    );

    final isNative = _videoStore is NativeVideoStore;
    final isLandscape = context.isLandscape;
    // Null where there is no full screen, since a tap waits for a second one
    // otherwise. Read inside an Observer, so that the setting counts right away.
    VoidCallback? toggleFullScreen() =>
        isLandscape && !settingsStore.landscapeForceVerticalChat
        ? () => settingsStore.fullScreen = !settingsStore.fullScreen
        : null;

    Widget buildOverlay() => GestureDetector(
      // All of the video takes taps, except over Twitch's own page. That can
      // have buttons only it knows, like the one that confirms your age.
      behavior: isNative ? HitTestBehavior.opaque : null,
      onLongPress: _videoStore.handleToggleOverlay,
      onDoubleTap: toggleFullScreen(),
      onTap: () {
        if (_chatStore.assetsStore.showEmoteMenu) {
          _chatStore.assetsStore.showEmoteMenu = false;
        } else if (_wasWriting) {
          _chatStore.unfocusInput();
        } else {
          _videoStore.handleVideoTap();
        }
      },
      child: Observer(
        builder: (_) {
          final videoOverlay = VideoOverlay(
            videoStore: _videoStore,
            chatStore: _chatStore,
            settingsStore: settingsStore,
            hasPictureInPicture: _hasPictureInPicture,
          );

          if (_videoStore.paused ||
              _videoStore.streamInfo == null ||
              _videoStore.loading) {
            return videoOverlay;
          }

          return AnimatedOpacity(
            opacity: _videoStore.overlayVisible ? 1.0 : 0.0,
            curve: Curves.ease,
            duration: const Duration(milliseconds: 200),
            child: ColoredBox(
              color: Colors.transparent,
              child: IgnorePointer(
                ignoring: !_videoStore.overlayVisible,
                // Faded out, the live dot would still ask for every frame.
                child: TickerMode(
                  enabled: _videoStore.overlayVisible,
                  child: videoOverlay,
                ),
              ),
            ),
          );
        },
      ),
    );

    // The overlay, or what takes its place while the viewer has it turned off.
    // The native player's view keeps every touch to itself, so without
    // something over it the viewer couldn't hold it to get the overlay back,
    // pull it down, or leave full screen. Twitch's own page is left free, since
    // its buttons are what the viewer uses then.
    final controls = Listener(
      // The text field gives up the keyboard as soon as a finger lands outside
      // it, so by the time that counts as a tap it's too late to ask.
      onPointerDown: (_) =>
          _wasWriting = _chatStore.textFieldFocusNode.hasFocus,
      child: Observer(
        builder: (_) => settingsStore.showOverlay
            ? buildOverlay()
            : isNative
            ? GestureDetector(
                behavior: HitTestBehavior.opaque,
                onLongPress: _videoStore.handleToggleOverlay,
                onDoubleTap: toggleFullScreen(),
                child: const SizedBox.expand(),
              )
            : const SizedBox.shrink(),
      ),
    );

    final playerWithLoadingSign = Stack(
      children: [
        player,
        Positioned.fill(
          child: Observer(
            builder: (_) => AnimatedOpacity(
              opacity: _videoStore.loading ? 1.0 : 0.0,
              // Appear instantly to cover native player placeholders during
              // recovery; fade out smoothly when playback resumes.
              duration: _videoStore.loading
                  ? Duration.zero
                  : const Duration(milliseconds: 300),
              curve: Curves.easeOut,
              // TickerMode stops the spinner's repeating animation while
              // hidden — opacity 0 skips painting but would otherwise keep
              // scheduling frames for the whole video session.
              child: IgnorePointer(
                child: TickerMode(
                  enabled: _videoStore.loading,
                  child: const ColoredBox(
                    color: Colors.black,
                    child: Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          color: Colors.white38,
                          strokeWidth: 2,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    final video = Stack(children: [playerWithLoadingSign, controls]);

    final chat = Observer(
      builder: (context) {
        final bool chatOnly = !settingsStore.showVideo;

        return Stack(
          children: [
            ChatTabs(
              key: _chatKey,
              chatTabsStore: _chatTabsStore,
              // In chat-only mode, account for the blurred AppBar height
              listPadding: chatOnly
                  ? EdgeInsets.only(top: context.safePaddingTop)
                  : null,
            ),
            Observer(
              builder: (_) => AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                child: _chatStore.notification != null
                    ? Align(
                        alignment: Alignment.topCenter,
                        child: Padding(
                          padding: EdgeInsets.only(
                            top: chatOnly ? context.safePaddingTop : 0,
                          ),
                          child: FrostyNotification(
                            message: _chatStore.notification!,
                            onDismissed: _chatStore.clearNotification,
                          ),
                        ),
                      )
                    : null,
              ),
            ),
          ],
        );
      },
    );

    final videoChat = Observer(
      builder: (context) {
        _scheduleSystemUiModeSync(
          immersive:
              context.isLandscape && !settingsStore.landscapeForceVerticalChat,
        );

        // Build a blurred AppBar when in chat-only mode (no video)
        PreferredSizeWidget? chatOnlyBlurredAppBar;
        if (!settingsStore.showVideo) {
          final streamInfo = _videoStore.streamInfo;

          chatOnlyBlurredAppBar = AppBar(
            centerTitle: false,
            elevation: 0,
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            systemOverlayStyle: statusBarOver(context.theme.brightness),
            title: StreamInfoBar(
              streamInfo: streamInfo,
              offlineChannelInfo: _videoStore.offlineChannelInfo,
              displayName: _chatStore.displayName,
              userLogin: _chatStore.channelName,
              isCompact: true,
              // Until Twitch answers, the channel may well be live.
              isOffline: _videoStore.offlineChannelInfo != null,
              isInSharedChatMode: _chatStore.isInSharedChatMode,
              showTextShadows: false,
            ),
            flexibleSpace: BlurredContainer(
              gradientDirection: GradientDirection.up,
              child: const SizedBox.expand(),
            ),
          );
        }

        return Scaffold(
          extendBody: true,
          extendBodyBehindAppBar: true,
          appBar: chatOnlyBlurredAppBar,
          body: Observer(
            builder: (context) {
              if (context.isLandscape &&
                  !settingsStore.landscapeForceVerticalChat) {
                final landscapeChat = AnimatedContainer(
                  curve: Curves.ease,
                  duration: _isDividerDragging
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  width: _chatStore.expandChat
                      ? context.screenWidth / 2
                      : context.screenWidth * settingsStore.chatWidth,
                  color: settingsStore.fullScreen
                      ? Colors.black.withValues(
                          alpha: settingsStore.fullScreenChatOverlayOpacity,
                        )
                      : context.scaffoldColor,
                  child: chat,
                );

                final overlayChat = Visibility(
                  visible: settingsStore.fullScreenChatOverlay,
                  maintainState: true,
                  child: Theme(
                    data: FrostyThemes(
                      colorSchemeSeed: Color(settingsStore.accentColor),
                    ).dark,
                    child: DefaultTextStyle(
                      style: context.defaultTextStyle.copyWith(
                        color: context.frostyColors.overlayOnSurface,
                      ),
                      child: landscapeChat,
                    ),
                  ),
                );

                // These lie beside the wrapper around the video, not in it,
                // so they need a pull of their own.
                final videoTouches = _buildPipDragDetector(child: controls);

                // What a LayoutBuilder reads isn't noticed when it changes.
                final isChatLeft = settingsStore.landscapeChatLeftSide;

                return ColoredBox(
                  color: settingsStore.showVideo
                      ? Colors.black
                      : context.scaffoldColor,
                  child: settingsStore.showVideo
                      ? settingsStore.fullScreen
                            ? Stack(
                                children: [
                                  _buildPipGestureWrapper(
                                    child: playerWithLoadingSign,
                                  ),
                                  LayoutBuilder(
                                    builder: (context, constraints) {
                                      final totalWidth = constraints.maxWidth;
                                      final chatWidth = _chatStore.expandChat
                                          ? 0.5
                                          : settingsStore.chatWidth;

                                      final draggableDivider = Observer(
                                        builder: (_) => DraggableDivider(
                                          currentWidth: chatWidth,
                                          maxWidth: 0.6,
                                          isResizableOnLeft: isChatLeft,
                                          showHandle:
                                              _videoStore.overlayVisible &&
                                              settingsStore
                                                  .fullScreenChatOverlay,
                                          onDragStart: () {
                                            setState(() {
                                              _isDividerDragging = true;
                                            });
                                          },
                                          onDrag: (newWidth) {
                                            if (!_chatStore.expandChat) {
                                              settingsStore.chatWidth =
                                                  newWidth;
                                            }
                                          },
                                          onDragEnd: () {
                                            setState(() {
                                              _isDividerDragging = false;
                                            });
                                          },
                                        ),
                                      );

                                      return Stack(
                                        children: [
                                          Row(
                                            children: isChatLeft
                                                ? [
                                                    overlayChat,
                                                    Expanded(
                                                      child: videoTouches,
                                                    ),
                                                  ]
                                                : [
                                                    Expanded(
                                                      child: videoTouches,
                                                    ),
                                                    overlayChat,
                                                  ],
                                          ),
                                          if (settingsStore
                                              .fullScreenChatOverlay)
                                            Positioned(
                                              top: 0,
                                              bottom: 0,
                                              left: isChatLeft
                                                  ? (totalWidth * chatWidth) -
                                                        12
                                                  : null,
                                              right: !isChatLeft
                                                  ? (totalWidth * chatWidth) -
                                                        12
                                                  : null,
                                              child: draggableDivider,
                                            ),
                                        ],
                                      );
                                    },
                                  ),
                                ],
                              )
                            : SafeArea(
                                bottom: false,
                                left:
                                    settingsStore.landscapeCutout !=
                                        LandscapeCutoutType.left &&
                                    settingsStore.landscapeCutout !=
                                        LandscapeCutoutType.both,
                                right:
                                    settingsStore.landscapeCutout !=
                                        LandscapeCutoutType.right &&
                                    settingsStore.landscapeCutout !=
                                        LandscapeCutoutType.both,
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final availableWidth = constraints.maxWidth;
                                    final chatWidth = _chatStore.expandChat
                                        ? 0.5
                                        : settingsStore.chatWidth;

                                    // Create the landscape chat container with proper styling
                                    final chatContainer = AnimatedContainer(
                                      curve: Curves.ease,
                                      duration: _isDividerDragging
                                          ? Duration.zero
                                          : const Duration(milliseconds: 200),
                                      width: availableWidth * chatWidth,
                                      color: settingsStore.fullScreen
                                          ? Colors.black.withValues(
                                              alpha: settingsStore
                                                  .fullScreenChatOverlayOpacity,
                                            )
                                          : context.scaffoldColor,
                                      child: chat,
                                    );

                                    final draggableDivider = Observer(
                                      builder: (_) => DraggableDivider(
                                        currentWidth: chatWidth,
                                        maxWidth: 0.6,
                                        isResizableOnLeft: isChatLeft,
                                        showHandle: _videoStore.overlayVisible,
                                        onDragStart: () {
                                          setState(() {
                                            _isDividerDragging = true;
                                          });
                                        },
                                        onDrag: (newWidth) {
                                          if (!_chatStore.expandChat) {
                                            settingsStore.chatWidth = newWidth;
                                          }
                                        },
                                        onDragEnd: () {
                                          setState(() {
                                            _isDividerDragging = false;
                                          });
                                        },
                                      ),
                                    );

                                    return Stack(
                                      children: [
                                        Row(
                                          children: isChatLeft
                                              ? [
                                                  chatContainer,
                                                  Expanded(
                                                    child:
                                                        _buildPipGestureWrapper(
                                                          child: video,
                                                        ),
                                                  ),
                                                ]
                                              : [
                                                  Expanded(
                                                    child:
                                                        _buildPipGestureWrapper(
                                                          child: video,
                                                        ),
                                                  ),
                                                  chatContainer,
                                                ],
                                        ),
                                        Positioned(
                                          top: 0,
                                          bottom: 0,
                                          left: isChatLeft
                                              ? (availableWidth * chatWidth) -
                                                    12
                                              : null,
                                          right: !isChatLeft
                                              ? (availableWidth * chatWidth) -
                                                    12
                                              : null,
                                          child: draggableDivider,
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              )
                      : SafeArea(child: chat),
                );
              }
              return SafeArea(
                // Keep chat-only scrolling under the blurred app bar, but
                // ensure video does not bleed into the system status bar.
                top: settingsStore.showVideo,
                bottom: false,
                child: settingsStore.showVideo
                    ? LayoutBuilder(
                        builder: (context, constraints) {
                          final videoWidth = _videoWidthAboveChat(constraints);
                          return Stack(
                            children: [
                              Column(
                                children: [
                                  Container(
                                    height: videoWidth * 9 / 16,
                                    // Beside a narrower video.
                                    color: videoWidth < constraints.maxWidth
                                        ? Colors.black
                                        : null,
                                  ),
                                  Expanded(child: chat),
                                ],
                              ),
                              Positioned(
                                top: 0,
                                left: (constraints.maxWidth - videoWidth) / 2,
                                width: videoWidth,
                                child: _buildPipGestureWrapper(
                                  child: video,
                                  aspectRatio: 16 / 9,
                                ),
                              ),
                            ],
                          );
                        },
                      )
                    : chat,
              );
            },
          ),
        );
      },
    );

    // Android shrinks the whole app, so only the video is left on the screen.
    return _isInAndroidPip ? player : videoChat;
  }

  @override
  void dispose() {
    // Remove observer for app lifecycle events
    WidgetsBinding.instance.removeObserver(this);

    final wasOnTop = _open.lastOrNull == this;
    _open.remove(this);
    if (wasOnTop && _open.isNotEmpty) {
      // Nothing may be drawn anew while the screen is being taken apart.
      final below = _open.last;
      WidgetsBinding.instance.addPostFrameCallback((_) => below._uncover());
    }

    _chatTabsStore.dispose();

    _videoStore.dispose();

    _animationController.dispose();
    _pipDragDistance.dispose();

    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: SystemUiOverlay.values,
    );

    SystemChrome.setPreferredOrientations([]);

    super.dispose();
  }
}

/// Follows a finger that pulls down. When the layout changes under the finger
/// this goes away and hears nothing more, so it calls the pull off itself.
class _PullDown extends StatefulWidget {
  const _PullDown({
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
    required this.onCancel,
    required this.child,
  });

  final GestureDragStartCallback onStart;
  final GestureDragUpdateCallback onUpdate;
  final GestureDragEndCallback onEnd;
  final VoidCallback onCancel;
  final Widget child;

  @override
  State<_PullDown> createState() => _PullDownState();
}

class _PullDownState extends State<_PullDown> {
  @override
  Widget build(BuildContext context) => GestureDetector(
    onPanStart: widget.onStart,
    onPanUpdate: widget.onUpdate,
    onPanEnd: widget.onEnd,
    onPanCancel: widget.onCancel,
    child: widget.child,
  );

  @override
  void dispose() {
    // Nothing may be drawn anew while the screen is being taken apart.
    final callOff = widget.onCancel;
    WidgetsBinding.instance.addPostFrameCallback((_) => callOff());
    super.dispose();
  }
}

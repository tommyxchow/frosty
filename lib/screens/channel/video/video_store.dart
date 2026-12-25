import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/constants.dart';
import 'package:frosty/models/channel.dart';
import 'package:frosty/models/stream.dart';
import 'package:frosty/screens/channel/video/chat_latency_sync.dart';
import 'package:frosty/screens/channel/video/stream_info_poller.dart';
import 'package:frosty/screens/channel/video/video_player_interface.dart';
import 'package:frosty/screens/channel/video/video_timing_constants.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobx/mobx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_pip_mode/simple_pip.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

part 'video_store.g.dart';

class VideoStore = VideoStoreBase with _$VideoStore;

abstract class VideoStoreBase with Store implements VideoPlayerInterface {
  final TwitchApi twitchApi;

  /// The userlogin of the current channel.
  @override
  final String userLogin;

  /// The user ID of the current channel.
  final String userId;

  final AuthStore authStore;

  @override
  final SettingsStore settingsStore;

  /// Which phone this runs on. Only tests pass these, since they run on neither.
  final bool _isAndroid;
  final bool _isIOS;

  /// Tells the time for spacing out stream info requests.
  final DateTime Function() _now;

  /// The [SimplePip] instance used for initiating PiP on Android.
  final pip = SimplePip();
  late final ChatLatencySync _chatLatencySync =
      ChatLatencySync(settingsStore: settingsStore);
  late final StreamInfoPoller _streamInfoPoller = StreamInfoPoller(
    twitchApi: twitchApi,
    userLogin: userLogin,
    userId: userId,
    now: _now,
  );

  var _firstTimeSettingQuality = true;
  var _highLatencyCount = 0;

  /// Whether [initVideo] should run on the next [onPageFinished].
  ///
  /// Dart-controlled rather than JS-side (`window._injected`) to avoid race
  /// conditions when `loadRequest` fires before the previous page fully
  /// loads — but re-armed by `onPageStarted` on *every* navigation so it
  /// keeps the page-scoped lifetime the JS flag had for free. This controller
  /// outlives the [Video] widget, which reloads [videoUrl] on each mount, and
  /// a flag only [handleRefresh] reset left those reloads permanently
  /// uninitialized: no play/pause listeners, no `_videoEl`, no autoplay, no
  /// overlay CSS, and no recovery short of restarting the app.
  var _needsInit = true;

  /// Whether the *user* paused, as opposed to the page pausing itself.
  ///
  /// Backgrounding can suspend playback with no way for the page to resume on
  /// its own — the native store recovers via `play()` on resume, the webview
  /// store had no equivalent. This distinguishes "resume it for them" from
  /// "they meant it".
  var _userPaused = false;

  /// Whether another channel lies on top of this one.
  var _isCovered = false;

  /// The video web view params used for enabling auto play.
  late final PlatformWebViewControllerCreationParams _videoWebViewParams;

  /// The webview controller used for injecting JavaScript to control the webview and video player.
  late final WebViewController videoWebViewController =
      WebViewController.fromPlatformCreationParams(_videoWebViewParams)
        ..setBackgroundColor(Colors.black)
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..addJavaScriptChannel(
          'Latency',
          onMessageReceived: (message) {
            final receivedLatency = message.message;
            _latency = receivedLatency;

            // Parse latency from abbreviated format: "5s" -> 5.0
            final numericPart = receivedLatency.replaceAll(
              RegExp(r'[^0-9.]'),
              '',
            );
            final latencyAsDouble = double.tryParse(numericPart);

            // Auto-recover when latency climbs too high.
            // Intentionally skips the chat delay sync — the stale value
            // would desync chat further. Recovery will restore it.
            if (latencyAsDouble != null &&
                latencyAsDouble >= VideoTimingConstants.highLatencyThresholdSeconds &&
                !_paused &&
                !_loading) {
              _highLatencyCount++;
              if (_highLatencyCount == 1) {
                debugPrint(
                  'VideoStore: high latency (${latencyAsDouble.round()}s), seeking to live edge',
                );
                try {
                  videoWebViewController.runJavaScript('''
                    (function() {
                      const v = window._videoEl || document.querySelector("video");
                      if (v && v.buffered.length > 0) {
                        v.currentTime = v.buffered.end(v.buffered.length - 1);
                      }
                    })();
                  ''');
                } catch (e) {
                  debugPrint(e.toString());
                }
              } else {
                debugPrint(
                  'VideoStore: latency still high (${latencyAsDouble.round()}s), refreshing',
                );
                _highLatencyCount = 0;
                handleRefresh();
              }
              return;
            }
            _highLatencyCount = 0;

            if (latencyAsDouble != null) {
              _chatLatencySync.report(latencyAsDouble);
            }
          },
        )
        ..addJavaScriptChannel(
          'StreamQualities',
          onMessageReceived: (message) async {
            final data = jsonDecode(message.message) as List;
            _availableStreamQualities = data
                .map((item) => item as String)
                .toList();
            if (_firstTimeSettingQuality) {
              _firstTimeSettingQuality = false;
              if (settingsStore.defaultToHighestQuality) {
                await _setStreamQualityIndex(1);
                return;
              }
              final prefs = await SharedPreferences.getInstance();
              final lastStreamQuality =
                  prefs.getString(lastStreamQualityKey(userLogin));
              if (lastStreamQuality == null) return;
              setStreamQuality(lastStreamQuality);
            }
          },
        )
        ..addJavaScriptChannel(
          'VideoPause',
          onMessageReceived: (message) {
            _paused = true;
            if (_isAndroid) pip.setIsPlaying(false);
          },
        )
        ..addJavaScriptChannel(
          'VideoPlaying',
          onMessageReceived: (message) {
            _loading = false;
            _paused = false;
            if (_isAndroid) pip.setIsPlaying(true);
            // It was still loading when another channel opened on top.
            if (_isCovered) _tellVideoTo('pause');
          },
        )
        ..addJavaScriptChannel(
          'PipEntered',
          onMessageReceived: (message) => _setPipActive(true),
        )
        ..addJavaScriptChannel(
          'PipExited',
          onMessageReceived: (message) => _setPipActive(false),
        )
        ..setNavigationDelegate(
          NavigationDelegate(
            // Every real navigation invalidates the injected JS context, so
            // every one must re-arm init. Unconditional is safe: the
            // onPageFinished handler below still filters on videoUrl.
            onPageStarted: (url) => _needsInit = true,
            onPageFinished: (url) async {
              if (url != videoUrl) return;
              if (!_needsInit) return;
              _needsInit = false;
              await initVideo();
              _acceptContentWarning();
            },
          ),
        );

  /// The timer that handles hiding the overlay automatically
  Timer? _overlayTimer;

  /// Tracks the pre-PiP overlay visibility so we can restore it on exit.
  bool _overlayWasVisibleBeforePip = true;

  /// The timer that handles periodic stream info updates
  Timer? _streamInfoTimer;

  /// Timer for periodic JavaScript state cleanup to prevent memory accumulation.
  Timer? _jsCleanupTimer;

  /// Disposes the overlay reactions.
  late final ReactionDisposer _disposeOverlayReaction;

  /// Disposes the video mode reaction for timer management.
  late final ReactionDisposer _disposeVideoModeReaction;

  ReactionDisposer? _disposeAndroidAutoPipReaction;

  /// Whether this Android can start picture-in-picture by itself. Null until it
  /// has answered.
  bool? _autoPipAvailable;

  var _disposed = false;

  /// Disposes the latency settings reaction.
  ReactionDisposer? _disposeLatencySettingsReaction;

  @readonly
  var _loading = true;

  /// If the video is currently paused.
  ///
  /// Does not pause or play the video, only used for rendering state of the overlay.
  @readonly
  var _paused = true;

  /// If the overlay is should be visible.
  @readonly
  var _overlayVisible = true;

  /// The current stream info, used for displaying relevant info on the overlay.
  @readonly
  StreamTwitch? _streamInfo;

  /// The offline channel info, used for displaying channel details when offline.
  @readonly
  Channel? _offlineChannelInfo;

  @readonly
  List<String> _availableStreamQualities = [];

  // The WebView player has no access to the playback token, so sub-only
  // qualities can't be detected here.
  @override
  List<String> get restrictedStreamQualities => const [];

  // The current stream quality index
  @readonly
  int _streamQualityIndex = 0;

  // The current stream quality string
  @override
  String get streamQuality =>
      _availableStreamQualities.elementAtOrNull(_streamQualityIndex) ?? 'Auto';

  @readonly
  String? _latency;

  /// Whether the app is currently in picture-in-picture mode (iOS only).
  /// On Android, this state is not tracked since there's no programmatic exit.
  @readonly
  var _isInPipMode = false;

  /// The video URL to use for the webview.
  String get videoUrl =>
      'https://player.twitch.tv/?channel=$userLogin&muted=false&parent=frosty';

  VideoStoreBase({
    required this.userLogin,
    required this.userId,
    required this.twitchApi,
    required this.authStore,
    required this.settingsStore,
    bool? isAndroid,
    bool? isIOS,
    DateTime Function() now = DateTime.now,
  }) : _isAndroid = isAndroid ?? Platform.isAndroid,
       _isIOS = isIOS ?? Platform.isIOS,
       _now = now {
    // Reset chat delay to 0 to prevent starting with a stale value from
    // a previous channel.
    _chatLatencySync.reset();
    // Initialize the video webview params for iOS to enable video autoplay.
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      _videoWebViewParams = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    } else {
      _videoWebViewParams = const PlatformWebViewControllerCreationParams();
    }

    // Initialize the video webview params for Android to enable video autoplay.
    if (videoWebViewController.platform is AndroidWebViewController) {
      (videoWebViewController.platform as AndroidWebViewController)
          .setMediaPlaybackRequiresUserGesture(false);
    }

    // Initialize the [_overlayTimer] to auto-hide the overlay after a delay (default 5 seconds).
    _scheduleOverlayHide();

    // Initialize a reaction that incrementally applies/removes overlay customizations
    // without reloading the webview (which would tear down the HLS stream).
    _disposeOverlayReaction = reaction((_) => settingsStore.showOverlay, (
      showOverlay,
    ) async {
      if (showOverlay) {
        await _hideDefaultOverlay();
        if (settingsStore.showLatency || settingsStore.autoSyncChatDelay) {
          await _listenOnLatencyChanges();
        }
        await updateStreamQualities();
      } else {
        _showDefaultOverlay();
        _stopLatencyTracker();
      }
    });

    // Initialize a reaction to manage timers based on video mode
    _disposeVideoModeReaction = reaction((_) => settingsStore.showVideo, (
      showVideo,
    ) {
      if (showVideo) {
        // In video mode, stop the timer since overlay taps handle refreshing
        _stopStreamInfoTimer();
        _startJsCleanupTimer();
      } else {
        // In chat-only mode, start the timer for automatic updates
        _startStreamInfoTimer();
        _stopJsCleanupTimer();
        // Ensure overlay timer is active for clean UI
        _scheduleOverlayHide();
        // The tracker's 60s cycle opens the Twitch settings menu via DOM
        // queries — keep that off when the player isn't even visible.
        _stopLatencyTracker();
      }
    });

    // Check initial state and start timer if already in chat-only mode
    if (!settingsStore.showVideo) {
      _startStreamInfoTimer();
      _scheduleOverlayHide();
    } else {
      _startJsCleanupTimer();
    }

    // On Android, enable auto PiP mode (setAutoEnterEnabled) if the device supports it.
    if (_isAndroid) {
      _disposeAndroidAutoPipReaction = reaction(
        (_) => settingsStore.showVideo,
        (_) async {
          // setAutoPipMode is only implemented on Android S+ — invoking it on
          // older versions throws a PlatformException, so skip when unavailable.
          _autoPipAvailable ??= await SimplePip.isAutoPipAvailable;
          if (_disposed || !_autoPipAvailable!) return;
          pip.setAutoPipMode(autoEnter: settingsStore.showVideo);
        },
        fireImmediately: true,
      );
    }

    updateStreamInfo();

    // React to changes in latency-related settings mid-session
    // This handles the case where user toggles autoSyncChatDelay or showLatency
    // while already watching a stream
    _disposeLatencySettingsReaction = reaction(
      (_) => (settingsStore.showLatency, settingsStore.autoSyncChatDelay),
      (values) async {
        final (showLatency, autoSync) = values;
        // Tracker only runs against the live player iframe — skip in
        // chat-only mode and when the custom overlay is off.
        if (!settingsStore.showVideo || !settingsStore.showOverlay) return;

        if (showLatency || autoSync) {
          // Start tracker if either setting is now enabled
          // The init() method is idempotent - won't double-start if already running
          await _listenOnLatencyChanges();

          // If autoSync was just enabled and we already have a cached latency
          // value (e.g. from showLatency tracking), apply it immediately instead
          // of waiting for the next tracker cycle (up to 60s).
          if (autoSync && _latency != null) {
            final numericPart = _latency!.replaceAll(
              RegExp(r'[^0-9.]'),
              '',
            );
            final latencyAsDouble = double.tryParse(numericPart);
            if (latencyAsDouble != null) {
              _chatLatencySync.report(latencyAsDouble);
            }
          }
        } else {
          // Stop tracker if both settings are now disabled
          _stopLatencyTracker();
        }
      },
    );
  }

  @override
  @action
  Future<void> updateStreamQualities() async {
    try {
      await videoWebViewController.runJavaScript(r'''
      _queuePromise(async () => {
        const settingsBtn = await _asyncQuerySelector('[data-a-target="player-settings-button"]');
        if (!settingsBtn) return;

        try {
          settingsBtn.click();

          const qualityItem = await _asyncQuerySelector('[data-a-target="player-settings-menu-item-quality"]');
          if (!qualityItem) return;
          qualityItem.click();

          // Wait until at least one quality option is rendered
          await _asyncQuerySelector(
            '[data-a-target="player-settings-menu"] input[name="player-settings-submenu-quality-option"] + label'
          );

          // Grab every label, normalise whitespace, return as array
          const qualities = Array.from(
            document.querySelectorAll(
              '[data-a-target="player-settings-menu"] input[name="player-settings-submenu-quality-option"] + label'
            )
          ).map(l => l.textContent.replace(/\s+/g, ' ').trim());

          StreamQualities.postMessage(JSON.stringify(qualities));
        } finally {
          // Always close the settings panel
          settingsBtn.click();
        }
      });
    ''');
    } catch (e) {
      debugPrint(e.toString());
    }
  }

  @override
  @action
  Future<void> setStreamQuality(String newStreamQuality) async {
    final indexOfStreamQuality = _availableStreamQualities.indexOf(
      newStreamQuality,
    );
    if (indexOfStreamQuality == -1) return;
    await _setStreamQualityIndex(indexOfStreamQuality);
  }

  @action
  Future<void> _setStreamQualityIndex(int newStreamQualityIndex) async {
    try {
      await videoWebViewController.runJavaScript('''
        _queuePromise(async () => {
          const settingsBtn = await _asyncQuerySelector('[data-a-target="player-settings-button"]');
          if (!settingsBtn) return;

          try {
            settingsBtn.click();

            const qualityItem = await _asyncQuerySelector('[data-a-target="player-settings-menu-item-quality"]');
            if (!qualityItem) return;
            qualityItem.click();

            await _asyncQuerySelector('[data-a-target="player-settings-submenu-quality-option"] input');
            const inputs = [...document.querySelectorAll('[data-a-target="player-settings-submenu-quality-option"] input')];
            if (inputs[$newStreamQualityIndex]) {
              inputs[$newStreamQualityIndex].click();
            }
          } finally {
            settingsBtn.click();
          }
        });
      ''');
      _streamQualityIndex = newStreamQualityIndex;
    } catch (e) {
      debugPrint(e.toString());
    }
  }

  /// Hides the default Twitch overlay elements using CSS injection.
  ///
  /// CSS rules apply automatically to present and future DOM elements,
  /// so no MutationObserver is needed.
  Future<void> _hideDefaultOverlay() async {
    try {
      await videoWebViewController.runJavaScript('''
        {
          if (!document.getElementById('frosty-overlay-styles')) {
            const style = document.createElement('style');
            style.id = 'frosty-overlay-styles';
            style.textContent = `
              .top-bar,
              .player-controls,
              #channel-player-disclosures,
              [data-a-target="player-overlay-preview-background"],
              [data-a-target="player-overlay-video-stats"] {
                display: none !important;
                visibility: hidden !important;
                pointer-events: none !important;
              }
            `;
            document.head.appendChild(style);
          }
        }
      ''');
    } catch (e) {
      debugPrint(e.toString());
    }
  }

  /// Removes the custom CSS that hides Twitch's default overlay,
  /// restoring the native Twitch player controls.
  void _showDefaultOverlay() {
    try {
      videoWebViewController.runJavaScript(
        "document.getElementById('frosty-overlay-styles')?.remove();",
      );
    } catch (e) {
      debugPrint(e.toString());
    }
  }

  Future<void> _acceptContentWarning() async {
    try {
      await videoWebViewController.runJavaScript('''
        {
          (async () => {
            const warningBtn = await _asyncQuerySelector('button[data-a-target*="content-classification-gate"]', 10000);

            if (warningBtn) {
              warningBtn.click();
            }
          })();
        }
      ''');
    } catch (e) {
      debugPrint(e.toString());
    }
  }

  /// Sets up visibility-aware latency tracking.
  ///
  /// Key optimizations over previous implementation:
  /// - Only tracks when overlay is visible (pauses when hidden)
  /// - Properly clears setTimeout IDs to prevent accumulation
  /// - Has explicit stop() method for cleanup
  /// - Skips cycles entirely when overlay hidden (saves CPU)
  Future<void> _listenOnLatencyChanges() async {
    try {
      await videoWebViewController.runJavaScript(_kLatencyTrackerJs);
      _updateLatencyTrackerVisibility(_overlayVisible);
    } catch (e) {
      debugPrint(e.toString());
    }
  }

  /// Tells the in-webview latency tracker to stop its polling cycle.
  /// Safe to call when the tracker hasn't been injected yet.
  void _stopLatencyTracker() {
    try {
      videoWebViewController.runJavaScript('window._latencyTracker?.stop()');
    } catch (e) {
      debugPrint(e.toString());
    }
  }

  /// Updates the latency tracker's overlay visibility state.
  ///
  /// When overlay is hidden, the latency tracker pauses its polling cycle
  /// to save CPU. When overlay becomes visible again, it resumes.
  ///
  /// However, if autoSyncChatDelay is enabled, the tracker always runs
  /// regardless of overlay visibility to keep chat delay accurate.
  void _updateLatencyTrackerVisibility(bool visible) {
    // Skip if latency tracking isn't active at all
    if (!settingsStore.showLatency && !settingsStore.autoSyncChatDelay) return;

    // If auto-sync is enabled, always keep tracker running (don't pause on hide)
    // to ensure chat delay stays synchronized even during long viewing sessions
    if (settingsStore.autoSyncChatDelay) {
      // Always report visible to keep tracking active
      try {
        videoWebViewController.runJavaScript(
          'window._latencyTracker?.setOverlayVisible(true)',
        );
      } catch (e) {
        debugPrint(e.toString());
      }
      return;
    }

    // Only pause/resume based on visibility if just showLatency is enabled
    try {
      videoWebViewController.runJavaScript(
        'window._latencyTracker?.setOverlayVisible($visible)',
      );
    } catch (e) {
      debugPrint(e.toString());
    }
  }

  /// Performs a soft reset of JavaScript state to prevent memory accumulation.
  ///
  /// This runs periodically during long viewing sessions to clear accumulated
  /// state without requiring a full page reload. Resets:
  /// - Promise queue (clears any stale promise chains)
  /// - Queue length counter
  /// - Generation counter (prevents stale callbacks from decrementing length)
  ///
  /// Only resets if queue is idle to avoid orphaning in-flight operations
  /// (which could leave the settings menu open).
  void _performJsSoftReset() {
    try {
      videoWebViewController.runJavaScript('''
        // Only reset if queue is idle to avoid orphaning in-flight operations
        if (window._promiseQueueLength === 0) {
          window._PROMISE_QUEUE = Promise.resolve();
          window._promiseQueueGen = (window._promiseQueueGen || 0) + 1;
        }
      ''');
    } catch (e) {
      debugPrint('JS soft reset error: $e');
    }
  }

  /// Initializes the video webview.
  @action
  Future<void> initVideo() async {
    if (await videoWebViewController.currentUrl() != videoUrl) return;
    try {
      await videoWebViewController.runJavaScript(_kInitVideoJs);
      if (!settingsStore.showOverlay) return;
      await _hideDefaultOverlay();
      // Start latency tracking if either showLatency (user-visible) or
      // autoSyncChatDelay (needs latency to sync chat) is enabled.
      if (settingsStore.showLatency || settingsStore.autoSyncChatDelay) {
        await _listenOnLatencyChanges();
      }
      await updateStreamQualities();
    } catch (e) {
      debugPrint(e.toString());
    }
  }

  /// Called whenever the video/overlay is tapped.
  @override
  @action
  void handleVideoTap() {
    if (_isInPipMode) {
      _overlayVisible = true;
      return;
    }

    _overlayTimer?.cancel();

    if (_overlayVisible) {
      _overlayVisible = false;
      // Notify latency tracker to pause when overlay hidden
      _updateLatencyTrackerVisibility(false);
    } else {
      updateStreamInfo(forceUpdate: true);

      _overlayVisible = true;
      // Notify latency tracker to resume when overlay visible
      _updateLatencyTrackerVisibility(true);
      _scheduleOverlayHide();
    }
  }

  /// Starts the periodic stream info timer for chat-only mode.
  void _startStreamInfoTimer() {
    // Only start if not already active
    if (_streamInfoTimer?.isActive != true) {
      _streamInfoTimer = Timer.periodic(
        VideoTimingConstants.webviewStreamInfoInterval,
        (_) => updateStreamInfo(),
      );
    }
  }

  /// Stops the periodic stream info timer.
  void _stopStreamInfoTimer() {
    if (_streamInfoTimer?.isActive == true) {
      _streamInfoTimer?.cancel();
      _streamInfoTimer = null;
    }
  }

  void _startJsCleanupTimer() {
    if (_jsCleanupTimer?.isActive == true) return;

    _jsCleanupTimer = Timer.periodic(
      VideoTimingConstants.jsCleanupInterval,
      (_) => _performJsSoftReset(),
    );
  }

  void _stopJsCleanupTimer() {
    _jsCleanupTimer?.cancel();
    _jsCleanupTimer = null;
  }

  void _scheduleOverlayHide([
    Duration delay = VideoTimingConstants.overlayAutoHide,
  ]) {
    _overlayTimer?.cancel();

    if (_isInPipMode) {
      _overlayVisible = true;
      return;
    }

    _overlayTimer = Timer(delay, () {
      if (_isInPipMode) return;

      runInAction(() {
        _overlayVisible = false;
      });
      // Notify latency tracker to pause when overlay auto-hides
      _updateLatencyTrackerVisibility(false);
    });
  }

  @override
  @action
  void handleAndroidPipChanged(bool isInPip) => _setPipActive(isInPip);

  /// Shared PiP enter/exit state machine.
  ///
  /// Driven by the Android activity callback and, on iOS, by the web PiP API
  /// events posted from the page. Android previously reached neither — the
  /// callback was routed only to the native store — so `_isInPipMode` stayed
  /// false for the whole PiP session and the overlay kept auto-hiding.
  @action
  void _setPipActive(bool isInPip) {
    if (isInPip == _isInPipMode) return;

    if (isInPip) {
      _overlayWasVisibleBeforePip = _overlayVisible;
      _isInPipMode = true;
      _overlayTimer?.cancel();
      _overlayVisible = true;
    } else {
      _isInPipMode = false;
      if (_overlayWasVisibleBeforePip) {
        _updateLatencyTrackerVisibility(true);
        _scheduleOverlayHide();
      } else {
        _overlayVisible = false;
        _updateLatencyTrackerVisibility(false);
      }
    }
  }

  /// Resumes playback when the page paused itself rather than the user doing
  /// it. Safe to call spuriously — `play()` on an already-playing element is
  /// a no-op.
  ///
  /// Deliberately not called on PiP transitions: Twitch's embed refuses to
  /// play below 400x300 CSS pixels, and an Android PiP window is far under
  /// that, so a resume there is rejected no matter what we do.
  void _resumeIfSuspended() {
    if (!settingsStore.showVideo || !_paused || _userPaused) return;
    _tellVideoTo('play');
  }

  void _tellVideoTo(String action) {
    try {
      videoWebViewController.runJavaScript(
        '(window._videoEl || document.getElementsByTagName("video")[0])?.$action();',
      );
    } catch (e) {
      debugPrint(e.toString());
    }
  }

  /// Handles the app returning to the foreground.
  ///
  /// In chat-only mode this just refreshes the stream info. In video mode it
  /// also resumes playback if the page paused itself while backgrounded —
  /// the webview can be suspended when detached from the window and has no
  /// way to restart on its own, which previously left the player dead until
  /// a manual refresh. A pause the user asked for is left alone.
  @override
  @action
  void handleAppResume() {
    if (_isCovered) return;
    if (!settingsStore.showVideo) {
      updateStreamInfo(forceUpdate: true);
      return;
    }

    _resumeIfSuspended();
  }

  @override
  void setCovered(bool isCovered) {
    if (_disposed || isCovered == _isCovered) return;
    _isCovered = isCovered;
    if (isCovered) {
      if (settingsStore.showVideo) _tellVideoTo('pause');
      return;
    }
    // The other channel turned this off as it went away.
    if (_isAndroid && _autoPipAvailable == true) {
      pip.setAutoPipMode(autoEnter: settingsStore.showVideo);
    }
    updateStreamInfo(forceUpdate: true);
    if (settingsStore.showVideo && !_userPaused) _tellVideoTo('play');
  }

  /// Updates the stream info from the Twitch API.
  ///
  /// If the stream is offline, fetches channel information to show offline details.
  /// Set [forceUpdate] to true to bypass the rate limiting check.
  @override
  @action
  Future<void> updateStreamInfo({bool forceUpdate = false}) async {
    final result = await _streamInfoPoller.fetch(forceUpdate: forceUpdate);
    if (result == null) return;
    runInAction(() {
      if (result.stream != null) {
        _streamInfo = result.stream;
        _offlineChannelInfo = null;
        return;
      }
      _overlayTimer?.cancel();
      _loading = false;
      _streamInfo = null;
      _paused = true;
      _offlineChannelInfo = result.offlineChannel;
      // Restart overlay timer in chat-only mode even on error
      if (!settingsStore.showVideo) {
        _scheduleOverlayHide();
      }
    });
  }

  /// Handles the toggle overlay options.
  ///
  /// The toggle overlay option allows switching between the custom and Twitch's overlay by long-pressing the overlay.
  @override
  @action
  void handleToggleOverlay() {
    if (settingsStore.toggleableOverlay) {
      HapticFeedback.mediumImpact();

      settingsStore.showOverlay = !settingsStore.showOverlay;

      if (settingsStore.showOverlay) {
        _overlayVisible = true;
        _scheduleOverlayHide(VideoTimingConstants.overlayQuickHide);
      }
    }

    // Stream info timer is managed automatically by the video mode reaction
  }

  /// Refreshes the stream webview and updates the stream info.
  @override
  @action
  Future<void> handleRefresh() async {
    HapticFeedback.lightImpact();
    _loading = true;
    _paused = true;
    _userPaused = false;
    _firstTimeSettingQuality = true;
    _highLatencyCount = 0;
    _isInPipMode = false;
    _latency = null;
    _availableStreamQualities = [];

    _overlayTimer?.cancel();
    _scheduleOverlayHide();

    // Belt-and-braces: onPageStarted re-arms this for the loadRequest below
    // too, but don't depend on the delegate firing for an explicit refresh.
    _needsInit = true;

    _stopLatencyTracker();

    await videoWebViewController.loadRequest(Uri.parse(videoUrl));

    updateStreamInfo();
  }

  /// Play or pause the video depending on the current state of [_paused].
  @override
  void handlePausePlay() {
    // Remember the user's intent so handleAppResume knows whether a pause is
    // theirs or something the page did to itself.
    _userPaused = !_paused;
    _tellVideoTo(_paused ? 'play' : 'pause');
  }

  /// Initiate picture in picture if available.
  ///
  /// On Android, this will utilize the native Android PiP API.
  /// On iOS, this will utilize the web picture-in-picture API.
  @override
  void requestPictureInPicture() {
    try {
      if (_isAndroid) {
        _enterAndroidPip();
      } else if (_isIOS) {
        videoWebViewController.runJavaScript(
          '(window._videoEl || document.getElementsByTagName("video")[0])?.requestPictureInPicture();',
        );
      }
    } catch (e) {
      debugPrint(e.toString());
    }
  }

  Future<void> _enterAndroidPip() async {
    // Asking a phone without it closes the app on Android 7.
    if (_isCovered || !await SimplePip.isPipAvailable || _disposed) return;
    pip.enterPipMode(autoEnter: true);
  }

  /// Toggle picture-in-picture mode.
  ///
  /// If not in PiP mode, enters PiP mode.
  /// If already in PiP mode on iOS, exits PiP mode.
  /// On Android, always enters PiP mode (no programmatic exit or state tracking).
  @override
  @action
  void togglePictureInPicture() {
    try {
      if (_isIOS && _isInPipMode) {
        // Exit PiP mode on iOS
        videoWebViewController.runJavaScript('''
          (function() {
            if (document.pictureInPictureElement) {
              document.exitPictureInPicture();
            }
          })();
          ''');
      } else {
        // Enter PiP mode (both iOS and Android)
        requestPictureInPicture();
      }
    } catch (e) {
      debugPrint(e.toString());
    }
  }

  @override
  @action
  void dispose() {
    // Disable auto PiP when leaving so that we don't enter PiP on other screens.
    _disposed = true;
    if (_isAndroid && _autoPipAvailable == true) {
      pip.setAutoPipMode(autoEnter: false);
    }

    _overlayTimer?.cancel();
    _streamInfoTimer?.cancel();
    _jsCleanupTimer?.cancel();

    _disposeOverlayReaction();
    _disposeVideoModeReaction();
    _disposeAndroidAutoPipReaction?.call();
    _disposeLatencySettingsReaction?.call();

    // Explicitly stop latency tracker as defense-in-depth.
    // The Video widget also loads about:blank during disposal which clears
    // all JavaScript state, but this provides an extra safety layer.
    _stopLatencyTracker();
  }
}

// ---------------------------------------------------------------------------
// JS templates evaluated inside the Twitch player WebView.
// These are at the end of the file so the Dart code above stays readable.
// ---------------------------------------------------------------------------

/// Bootstraps the Twitch player iframe: promise queue, async query selector,
/// and play/pause/PiP event listeners that post back through Flutter's
/// JavaScriptChannels. Run once per page load from [VideoStoreBase.initVideo].
const _kInitVideoJs = r'''
  // Promise queue with length limit and generation tracking
  // Generation tracking prevents counter from going negative when queue resets
  window._PROMISE_QUEUE = Promise.resolve();
  window._promiseQueueLength = 0;
  window._promiseQueueGen = 0;

  window._queuePromise = (method) => {
    window._promiseQueueLength++;

    // Reset queue if it gets too long (prevents memory accumulation)
    if (window._promiseQueueLength > 30) {
      window._PROMISE_QUEUE = Promise.resolve();
      window._promiseQueueLength = 1;
      window._promiseQueueGen++;
    }

    const myGen = window._promiseQueueGen;

    window._PROMISE_QUEUE = window._PROMISE_QUEUE.then(async () => {
      try {
        await method();
      } catch (e) {
        console.warn('Queue promise error:', e);
      } finally {
        // Only decrement if still same generation (not reset)
        if (myGen === window._promiseQueueGen) {
          window._promiseQueueLength--;
        }
      }
    });

    return window._PROMISE_QUEUE;
  };
  window._asyncQuerySelector = (selector, timeout = 10000) => new Promise((resolve) => {
    let element = document.querySelector(selector);
    if (element) {
      return resolve(element);
    }

    let timeoutId;
    const observer = new MutationObserver(() => {
      element = document.querySelector(selector);
      if (element) {
        observer.disconnect();
        clearTimeout(timeoutId);
        resolve(element);
      }
    });
    // Must use subtree to detect nested elements in the player
    observer.observe(document.body, { childList: true, subtree: true });

    // Always set timeout with default of 10 seconds
    timeoutId = setTimeout(() => {
      observer.disconnect();
      resolve(undefined);
    }, timeout);
  });

  _queuePromise(async () => {
    const videoElement = await _asyncQuerySelector("video");

    // Null check in case element was not found within timeout
    if (!videoElement) {
      console.warn("Video element not found within timeout");
      return;
    }

    // Cache for reuse in play/pause/PiP calls
    window._videoEl = videoElement;

    // Prevent duplicate event listener registration
    if (!videoElement._listenersAdded) {
      videoElement._listenersAdded = true;

      videoElement.addEventListener("pause", () => {
        VideoPause.postMessage("video paused");
        if (videoElement.textTracks && videoElement.textTracks.length > 0) {
          videoElement.textTracks[0].mode = "hidden";
        }
      });
      videoElement.addEventListener("playing", () => {
        VideoPlaying.postMessage("video playing");
        // Ensure video is unmuted and captions are hidden
        videoElement.muted = false;
        videoElement.volume = 1.0;
        if (videoElement.textTracks && videoElement.textTracks.length > 0) {
          videoElement.textTracks[0].mode = "hidden";
        }
      });

      // Add PiP event listeners for iOS
      videoElement.addEventListener("enterpictureinpicture", () => {
        PipEntered.postMessage("pip entered");
      });
      videoElement.addEventListener("leavepictureinpicture", () => {
        PipExited.postMessage("pip exited");
      });
    }

    if (!videoElement.paused) {
      VideoPlaying.postMessage("video playing");
      // Ensure video is unmuted and captions are hidden
      videoElement.muted = false;
      videoElement.volume = 1.0;
      if (videoElement.textTracks && videoElement.textTracks.length > 0) {
        videoElement.textTracks[0].mode = "hidden";
      }
    }

    // Explicitly attempt autoplay in case the player loaded paused
    try { await videoElement.play(); } catch (e) {}
  });
''';

/// Periodic latency-tracker state machine running inside the Twitch player
/// WebView. Opens the stats panel, reads "Latency To Broadcaster", posts the
/// value through the `Latency` JavaScriptChannel, and closes the panel.
/// Pauses its cycle when the overlay is hidden (saves CPU).
const _kLatencyTrackerJs = r'''
  window._latencyTracker ??= {
    CYCLE_INTERVAL: 60000,
    STATS_ACTIVE_TIME: 1500,
    INITIAL_RETRY_INTERVAL: 3000,
    MAX_INITIAL_RETRIES: 4,

    cycleCount: 0,
    hasInitialLatency: false,
    timeoutId: null,
    isRunning: false,
    overlayVisible: true,
    isCycling: false,

    init() {
      if (this.isRunning) return;
      this.isRunning = true;
      if (!this.isCycling && !this.timeoutId) {
        this._cycle();
      }
    },

    stop() {
      this.isRunning = false;
      if (this.timeoutId) {
        clearTimeout(this.timeoutId);
        this.timeoutId = null;
      }
    },

    setOverlayVisible(visible) {
      this.overlayVisible = visible;
      // Resume immediately when overlay becomes visible
      if (visible && this.isRunning && !this.isCycling && !this.timeoutId) {
        this._cycle();
      }
    },

    async _cycle() {
      if (this.isCycling) return;
      this.isCycling = true;

      try {
        // Clear timeout ID synchronously at entry to prevent race conditions
        // (e.g., setOverlayVisible calling _cycle while timeout is firing)
        const currentTimeoutId = this.timeoutId;
        this.timeoutId = null;
        if (currentTimeoutId) {
          clearTimeout(currentTimeoutId);
        }

        if (!this.isRunning) return;

        // Skip cycle entirely if overlay not visible - major CPU savings
        if (!this.overlayVisible) {
          this.timeoutId = setTimeout(() => this._cycle(), 5000);
          return;
        }

        // Defer if another operation (e.g., quality selection) is using the settings menu
        if (window._promiseQueueLength > 0) {
          this.timeoutId = setTimeout(() => this._cycle(), 2000);
          return;
        }

        this.cycleCount++;
        const cycleStart = Date.now();

        await this._setStatsEnabled(true);

        // Wait longer on first cycle for stats to populate
        const waitTime = this.cycleCount === 1 ? 3000 : this.STATS_ACTIVE_TIME;
        await new Promise(resolve => setTimeout(resolve, waitTime));

        this._readLatency();
        await this._setStatsEnabled(false);

        if (!this.isRunning) return;

        const totalActiveTime = Date.now() - cycleStart;

        // Calculate next interval
        let nextInterval;
        if (!this.hasInitialLatency && this.cycleCount < this.MAX_INITIAL_RETRIES) {
          nextInterval = this.INITIAL_RETRY_INTERVAL;
        } else {
          nextInterval = this.CYCLE_INTERVAL - totalActiveTime;
        }

        // Schedule next cycle
        this.timeoutId = setTimeout(() => this._cycle(), Math.max(nextInterval, 1000));
      } finally {
        this.isCycling = false;
      }
    },

    async _setStatsEnabled(enable) {
      try {
        await _queuePromise(async () => {
          const settingsBtn = await _asyncQuerySelector('[data-a-target="player-settings-button"]');
          if (!settingsBtn) return;
          settingsBtn.click();

          const advancedItem = await _asyncQuerySelector('[data-a-target="player-settings-menu-item-advanced"]');
          if (!advancedItem) {
            settingsBtn.click();
            return;
          }
          advancedItem.click();

          const statsCheckbox = await _asyncQuerySelector('[data-a-target="player-settings-submenu-advanced-video-stats"] input');
          if (statsCheckbox && statsCheckbox.checked !== enable) {
            statsCheckbox.click();
          }

          settingsBtn.click();
        });
      } catch (error) {
        // Silently fail - stats panel may not be available
      }
    },

    _readLatency() {
      try {
        const latencyElement = document.querySelector('[aria-label="Latency To Broadcaster"]');
        if (latencyElement && latencyElement.textContent) {
          let latencyText = latencyElement.textContent.trim();

          // Convert to whole number with abbreviated unit: "4.69 sec." -> "5s"
          const match = latencyText.match(/([0-9.]+)\s*sec/i);
          if (match) {
            const rounded = Math.round(parseFloat(match[1]));
            latencyText = rounded + 's';
            this.hasInitialLatency = true;
          }

          if (window.Latency) {
            Latency.postMessage(latencyText);
          }
        }
      } catch (error) {
        // Silently fail
      }
    }
  };

  window._latencyTracker.init();
''';

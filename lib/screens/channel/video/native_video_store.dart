import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:better_native_video_player/better_native_video_player.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/services.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/apis/twitch_gql_api.dart';
import 'package:frosty/constants.dart';
import 'package:frosty/models/channel.dart';
import 'package:frosty/models/playback_access_token.dart';
import 'package:frosty/models/stream.dart';
import 'package:frosty/screens/channel/video/chat_latency_sync.dart';
import 'package:frosty/screens/channel/video/native_video_player_interface.dart';
import 'package:frosty/screens/channel/video/stream_info_poller.dart';
import 'package:frosty/screens/channel/video/video_timing_constants.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobx/mobx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simple_pip_mode/simple_pip.dart';

part 'native_video_store.g.dart';

class NativeVideoStore = NativeVideoStoreBase with _$NativeVideoStore;

abstract class NativeVideoStoreBase
    with Store
    implements NativeVideoPlayerInterface {
  static int _nextId = 0;
  static const _orSwitch =
      "or turn off Frosty's player in Settings, under Video.";

  /// With the controls off there is no button to refresh with.
  String get _refresh =>
      settingsStore.showOverlay ? 'Tap refresh' : 'Open the channel again';
  String get _videoStopped => 'The video stopped. $_refresh, $_orSwitch';

  @override
  final String userLogin;
  final String userId;
  final String displayName;
  final TwitchApi twitchApi;
  final TwitchGqlApi twitchGqlApi;
  final AuthStore authStore;

  @override
  final SettingsStore settingsStore;

  /// The clock and the phone's system, as named by [Platform.operatingSystem].
  /// Only tests pass their own.
  final DateTime Function() _now;
  final String _operatingSystem;
  bool get _isAndroid => _operatingSystem == 'android';
  bool get _isIOS => _operatingSystem == 'ios';

  @readonly
  NativeVideoPlayerController? _controller;

  Timer? _overlayTimer;
  Timer? _latencyTimer;
  Timer? _stallRecoveryTimer;
  Timer? _streamInfoTimer;
  var _stallRecoveryAttempt = 0;
  var _isStalled = false;
  Timer? _initRetryTimer;
  Timer? _healthyPlaybackTimer;
  DateTime? _lastRefreshTime;
  bool _overlayWasVisibleBeforePip = true;
  var _userPaused = false;

  /// Whether another channel lies on top of this one.
  var _isCovered = false;

  /// Whether the viewer closed Android's small window on a video that had
  /// already stopped. They didn't pause it, so it goes on once they are back,
  /// but not while the app is out of sight.
  var _waitsForReturn = false;

  /// Whether the video broke while it was paused from somewhere else, like the
  /// lock screen or by a call. It goes on once the viewer is back or presses
  /// play anywhere.
  var _brokeWhilePaused = false;

  /// When the player last said that it stopped playing.
  DateTime? _pausedAt;

  /// Whether nothing but the viewer may start the video.
  bool get _staysPaused =>
      _userPaused || _isCovered || _waitsForReturn || _brokeWhilePaused;

  String? _profileImageUrl;
  var _manualPipRequested = false;
  var _lastPipWasAutomatic = false;
  List<NativeVideoPlayerQuality> _qualityObjects = [];
  var _firstTimeSettingQuality = true;

  /// The quality to switch to with the first picture. By name, since its place
  /// in the list can change until then.
  String? _pendingQuality;
  var _disposed = false;
  var _initializing = true;
  var _initInFlight = false;
  var _controllerInitialized = false;

  /// Whether the player has been given the stream it is meant to play. Until
  /// then, what it says is about the last one.
  var _streamHandedOver = false;
  var _totalRefreshAttempts = 0;

  /// How often a player that broke was loaded afresh. An iPhone can play for more
  /// than [VideoTimingConstants.shortPlayWindow] before it says that a stream is
  /// broken, so these are only forgiven after a longer time.
  var _breaks = 0;

  /// Since when the stream plays without a break.
  DateTime? _playsSince;
  var _highLatencyCount = 0;

  /// Timestamp of the most recent transition into `_onPlaying`. A subsequent
  /// stall that arrives inside [VideoTimingConstants.shortPlayWindow] counts
  /// as a bounce; repeated bounces surface a tailored CDN-trouble error.
  DateTime? _lastPlayingStart;
  int _shortPlayBounceCount = 0;
  var _isQualitySwitching = false;
  Timer? _qualitySwitchGraceTimer;

  /// Set when an automatic refresh was suppressed because the user had
  /// paused (e.g. the playback session expired mid-pause). Consumed by
  /// [handlePausePlay] to refresh instead of playing a dead session.
  var _pendingRefreshOnResume = false;

  /// Set when the stream the player holds is over (the channel went offline)
  /// or never came because Twitch couldn't be reached. The next check that
  /// finds the channel live loads it, whatever that check was for.
  var _reloadWhenLive = false;

  /// When the stream last ran out while its channel was still live, and the
  /// app went looking for a new one. Null once the viewer asks for it.
  DateTime? _ranOutAt;
  bool get _ranOutLately {
    final at = _ranOutAt;
    return at != null &&
        _now().difference(at) < VideoTimingConstants.endedStreamGrace;
  }

  /// Whether Twitch couldn't be reached the last time it was asked about the
  /// channel.
  var _lastCheckFailed = false;
  var _initGeneration = 0;
  static final _bareResolutionRe = RegExp(r'^(\d+)p$');

  final _pip = SimplePip();
  late final ChatLatencySync _chatLatencySync = ChatLatencySync(
    settingsStore: settingsStore,
  );
  late final StreamInfoPoller _streamInfoPoller = StreamInfoPoller(
    twitchApi: twitchApi,
    userLogin: userLogin,
    userId: userId,
    now: _now,
  );
  ReactionDisposer? _disposeAndroidAutoPipReaction;
  ReactionDisposer? _disposeVideoModeReaction;

  /// Cached SimplePip.isAutoPipAvailable result. Populated by the Android
  /// auto-PiP reaction on first run; reused by dispose to avoid a redundant
  /// platform-channel call.
  bool? _autoPipAvailable;

  StreamSubscription<bool>? _pipSub;
  StreamSubscription<List<NativeVideoPlayerQuality>>? _qualitiesSub;
  StreamSubscription<bool>? _adBreakSub;

  /// True while a server-stitched ad break is playing (native player detects
  /// twitch-stitched-ad dateranges). Latency readings and play/buffer
  /// transitions are unreliable during ads, so recovery and chat sync are
  /// suspended rather than burning refresh attempts on ad-induced noise.
  var _isAdBreakActive = false;

  @readonly
  var _loading = true;

  @readonly
  var _paused = true;

  @readonly
  var _hasPlayedOnce = false;

  @readonly
  var _overlayVisible = true;

  @readonly
  StreamTwitch? _streamInfo;

  @readonly
  Channel? _offlineChannelInfo;

  /// Whether Twitch said so. A check that fails leaves this as it was.
  bool get _isOffline => _offlineChannelInfo != null;

  @readonly
  var _availableStreamQualities = <String>[];

  /// Qualities that exist for this stream but require a subscription
  /// (parsed from the playback token's restricted_bitrates).
  @readonly
  var _restrictedStreamQualities = <String>[];

  @readonly
  var _streamQualityIndex = 0;

  @override
  @computed
  String get streamQuality =>
      _availableStreamQualities.elementAtOrNull(_streamQualityIndex) ?? 'Auto';

  @readonly
  String? _latency;

  @readonly
  var _isInPipMode = false;

  @readonly
  var _isAudioOnlyMode = false;

  @readonly
  String? _error;

  NativeVideoStoreBase({
    required this.userLogin,
    required this.userId,
    required this.displayName,
    required this.twitchApi,
    required this.twitchGqlApi,
    required this.authStore,
    required this.settingsStore,
    @visibleForTesting DateTime Function() now = DateTime.now,
    @visibleForTesting String? operatingSystem,
  }) : _now = now,
       _operatingSystem = operatingSystem ?? Platform.operatingSystem {
    _chatLatencySync.reset();
    _scheduleOverlayHide();
    updateStreamInfo();
    _startStreamInfoTimer();

    // Skip eager init in chat-only mode — `play()` is what activates the
    // iOS audio session, so without it nothing is allocated.
    if (settingsStore.showVideo) {
      _controller = _createController();
      _initPlayer();
    } else {
      _loading = false;
      _initializing = false;
    }

    // `pause()` alone leaves the audio session, PiP controller, and URL
    // session alive on iOS, which blocks low-power sleep states. Full
    // dispose is the only path that deactivates the audio session.
    _disposeVideoModeReaction = reaction((_) => settingsStore.showVideo, (
      showVideo,
    ) {
      if (!showVideo) {
        _disposeController();
        _resetPlayerStateForChatOnly();
      } else if (_controller == null) {
        _initFreshController();
      }
    });

    if (_isAndroid) {
      // Explicit reaction on showVideo only (vs autorun, which re-runs on any
      // observable the closure happens to read). Caches the auto-PiP
      // availability check — it doesn't change within a session.
      _disposeAndroidAutoPipReaction = reaction(
        (_) => settingsStore.showVideo,
        (showVideo) async {
          _autoPipAvailable ??= await SimplePip.isAutoPipAvailable;
          if (_disposed || !_autoPipAvailable!) return;
          _pip.setAutoPipMode(autoEnter: _mayStartPipByItself);
        },
        fireImmediately: true,
      );
    }
  }

  NativeVideoPlayerController _createController() {
    final controller = NativeVideoPlayerController(
      id: _nextId++,
      autoPlay: true,
      showNativeControls: false,
      mediaInfo: NativeVideoPlayerMediaInfo(
        title: displayName,
        subtitle: 'Twitch',
        artworkUrl: _profileImageUrl,
      ),
    );
    controller.addActivityListener(_onPlayerActivity);
    return controller;
  }

  /// Pushes the channel's Now Playing metadata (lock screen / control center)
  /// to the native player using the cached profile image.
  void _applyNowPlayingMediaInfo() {
    if (_disposed || _controller == null) return;
    _controller!.setMediaInfo(
      NativeVideoPlayerMediaInfo(
        title: displayName,
        subtitle: _streamInfo?.title ?? 'Twitch',
        artworkUrl: _profileImageUrl,
      ),
    );
  }

  @action
  Future<void> _initPlayer() async {
    if (_initInFlight) return;
    _initInFlight = true;
    final generation = _initGeneration;
    // Asked for while the player starts, so the video doesn't wait for one
    // after the other.
    final token = _fetchPlaybackToken()..ignore();
    try {
      // Fetch profile image URL for Now Playing artwork (fire-and-forget).
      // _initPlayer re-runs on every hard refresh and chat-only toggle, so
      // skip the Helix call once the URL is cached.
      if (_profileImageUrl != null) {
        _applyNowPlayingMediaInfo();
      } else {
        twitchApi
            .getUser(id: userId)
            .then((user) {
              _profileImageUrl = user.profileImageUrl;
              _applyNowPlayingMediaInfo();
            })
            .catchError((e) {
              debugPrint('NativeVideoStore: profile image fetch failed: $e');
            });
      }

      await _controller!.initialize();
      if (_disposed || generation != _initGeneration) {
        // Don't reset _initInFlight here — a newer generation's _initPlayer
        // may already own the flag. Only the current generation should touch it.
        return;
      }

      _adBreakSub = _controller!.adBreakStream.listen((isActive) {
        _isAdBreakActive = isActive;
        debugPrint(
          'NativeVideoStore: ad break ${isActive ? 'started' : 'ended'}',
        );
      });

      _pipSub = _controller!.isPipEnabledStream.listen((isPip) {
        runInAction(() {
          // iOS-only bookkeeping: track whether PiP was triggered by gesture
          // (auto) or button (manual). Must run before _setPipActive mutates
          // _isInPipMode.
          if (isPip && !_isInPipMode) {
            _lastPipWasAutomatic = !_manualPipRequested;
            _manualPipRequested = false;
          } else if (!isPip && _isInPipMode) {
            _lastPipWasAutomatic = false;
          }
          _setPipActive(isPip);
        });
      });

      _qualitiesSub = _controller!.qualitiesStream.listen((qualities) {
        runInAction(() {
          // Filter out the plugin's auto entry (we add our own) and deduplicate.
          final seen = <String>{};
          final filtered = qualities
              .where((q) => !q.isAuto && seen.add(q.label))
              .toList();

          // Remove bare "{height}p" entries when a fps-suffixed version
          // (e.g. "160p30") exists at the same height. The bare entry is
          // typically a duplicate HLS variant with missing FRAME-RATE that
          // causes frozen video when selected.
          final labels = filtered.map((q) => q.label).toSet();
          filtered.removeWhere((q) {
            final bare = _bareResolutionRe.firstMatch(q.label);
            if (bare == null) return false;
            final height = bare.group(1)!;
            return labels.any(
              (l) => l != q.label && l.startsWith('${height}p'),
            );
          });

          final picked = streamQuality;

          // Reverse so highest quality comes first.
          _qualityObjects = filtered.reversed.toList();
          _availableStreamQualities = [
            'Auto',
            ..._qualityObjects.map((q) => q.label),
          ];
          _streamQualityIndex = max(
            0,
            _availableStreamQualities.indexOf(picked),
          );

          if (_firstTimeSettingQuality && qualities.isNotEmpty) {
            _firstTimeSettingQuality = false;
            if (settingsStore.defaultToHighestQuality) {
              final best = _availableStreamQualities.elementAtOrNull(1);
              if (best != null) _queueOrApplyInitialQuality(best);
            } else {
              SharedPreferences.getInstance()
                  .then((prefs) {
                    if (_disposed || _pendingQuality != null) return;
                    // The viewer was quicker.
                    if (_streamQualityIndex != 0) return;
                    final lastQuality = prefs.getString(
                      lastStreamQualityKey(userLogin),
                    );
                    if (lastQuality == null) return;
                    if (_availableStreamQualities.contains(lastQuality)) {
                      runInAction(
                        () => _queueOrApplyInitialQuality(lastQuality),
                      );
                    }
                  })
                  .catchError((e) {
                    debugPrint(
                      'NativeVideoStore: failed to read last quality: $e',
                    );
                  });
            }
          }
        });
      });

      _controllerInitialized = true;
    } catch (e, stackTrace) {
      if (_disposed || generation != _initGeneration) return;
      _initInFlight = false;
      await _handleLoadError(e, stackTrace, generation);
      return;
    }
    _initInFlight = false;
    await _runLoadStream(generation, token: token);
  }

  /// Wraps `_loadStream` with shared success/error handling. On success,
  /// clears `_error`; on failure, delegates to `_handleLoadError` for retry
  /// scheduling or error display. Used by both first-time init and refresh.
  Future<void> _runLoadStream(
    int generation, {
    Future<PlaybackAccessToken>? token,
  }) async {
    try {
      await _loadStream(generation, token: token ?? _fetchPlaybackToken());
      if (_disposed || generation != _initGeneration) return;
      runInAction(() {
        _error = null;
      });
    } catch (e, stackTrace) {
      if (_disposed || generation != _initGeneration) return;
      await _handleLoadError(e, stackTrace, generation);
    }
  }

  /// Asks Twitch for a fresh playback token.
  Future<PlaybackAccessToken> _fetchPlaybackToken() async {
    // Use web cookie token (works with web Client-ID) for ad-free playback.
    final authToken = authStore.gqlToken;
    try {
      return await twitchGqlApi.getPlaybackAccessToken(
        login: userLogin,
        authToken: authToken,
      );
    } catch (e) {
      if (authToken == null) rethrow;
      debugPrint('NativeVideoStore: auth token failed, retrying without: $e');
      if (e is UnauthorizedException) {
        // Twitch rejected the web session token — unlink it so the UI
        // reflects the true state and future loads skip this request.
        authStore.invalidateGqlToken();
      }
      return await twitchGqlApi.getPlaybackAccessToken(login: userLogin);
    }
  }

  /// Builds the HLS URL from [token] and loads it into the (already-initialized)
  /// controller. Used by both first-time init and user-initiated refresh (light
  /// refresh reuses the same AVPlayer via replaceCurrentItem internally, per
  /// Apple's HLS recovery guidance).
  Future<void> _loadStream(
    int generation, {
    required Future<PlaybackAccessToken> token,
  }) async {
    final playback = await token;

    if (_disposed ||
        generation != _initGeneration ||
        !settingsStore.showVideo) {
      return;
    }
    runInAction(
      () => _restrictedStreamQualities = playback.restrictedQualities,
    );
    final hlsUrl = twitchGqlApi.buildHlsUrl(login: userLogin, token: playback);

    _streamHandedOver = true;
    await _controller!.loadUrl(
      url: hlsUrl,
      headers: TwitchGqlApi.playbackHttpHeaders,
    );
    if (_disposed ||
        generation != _initGeneration ||
        !settingsStore.showVideo) {
      return;
    }
    await _controller!.configureForLivePlayback();
    _startLatencyPolling();
  }

  /// Shared error handler for both `_initPlayer` and `_reloadCurrentController`.
  /// Checks stream liveness, auto-retries if CDN is still serving stale
  /// manifests, or surfaces the error with the overlay visible.
  Future<void> _handleLoadError(
    Object e,
    StackTrace stackTrace,
    int generation,
  ) async {
    _initializing = false;
    // Wait for stream info so we can distinguish "offline" from "broken".
    await updateStreamInfo(forceUpdate: true);
    if (_disposed || generation != _initGeneration) return;
    debugPrint('NativeVideoStore load error: $e');
    if (runInAction(_waitForRestart)) return;
    if (_streamInfo != null) {
      _recordNativePlaybackError(
        e,
        stackTrace,
        'Native video load failed',
        information: ['channel=$userLogin', 'attempt=$_totalRefreshAttempts'],
      );
    }

    // Auto-retry if the stream is live — the CDN may still be serving
    // stale manifests right after a stream crash.
    if (_streamInfo != null &&
        _totalRefreshAttempts < VideoTimingConstants.maxRefreshAttempts) {
      _totalRefreshAttempts++;
      debugPrint(
        'NativeVideoStore: auto-retrying load '
        '(attempt $_totalRefreshAttempts/${VideoTimingConstants.maxRefreshAttempts})',
      );
      _initRetryTimer?.cancel();
      _initRetryTimer = Timer(VideoTimingConstants.initRetryDelay, () {
        if (!_disposed && generation == _initGeneration) {
          _handleRefresh(userInitiated: false);
        }
      });
      return;
    }

    runInAction(() {
      _loading = false;
      _paused = true;
      // An offline channel is expected to fail here and the overlay handles
      // it.
      if (_isOffline) return;
      _showErrorOrNoConnection("The video didn't load. $_refresh, $_orSwitch");
    });
  }

  /// Light refresh — reloads the stream URL on the existing controller.
  /// Skips platform view recreation, audio session churn, and subscription
  /// teardown. Per Apple's WWDC 2017 guidance, this is the preferred
  /// pattern: new AVPlayerItem via `replaceCurrentItem` on existing AVPlayer.
  @action
  Future<void> _reloadCurrentController() => _runLoadStream(_initGeneration);

  void _onPlayerActivity(PlayerActivityEvent event) {
    runInAction(() {
      switch (event.state) {
        case PlayerActivityState.playing:
          _onPlaying();
        case PlayerActivityState.buffering:
        case PlayerActivityState.loading:
          _onBufferingOrLoading(event.state);
        case PlayerActivityState.error:
          _onPlayerError(event.data);
        case PlayerActivityState.paused:
        case PlayerActivityState.stopped:
        case PlayerActivityState.idle:
          _onPaused();
        case PlayerActivityState.completed:
          _onPaused();
          _onRanOut();
        default:
          break;
      }
    });
  }

  /// Keeps the Android PiP window's play/pause remote action in sync with
  /// actual playback. Without this the button is stuck on whatever glyph the
  /// `mediaOnlyPause` layout started with, and `onPipAction` — which toggles
  /// blind — then does the opposite of what the button shows.
  void _syncPipPlaybackState({required bool isPlaying}) {
    // The window has one button for the whole app, which belongs to the channel
    // on top.
    if (!_isAndroid || _isCovered) return;
    _pip.setIsPlaying(isPlaying);
  }

  void _onPlaying() {
    // Only what is left of a stream that ended or failed.
    if (_waitsForReturn && (_isOffline || _needsReloadToPlay)) {
      _controller?.pause();
      return;
    }
    // It was still loading when another channel opened on top, or when the
    // viewer closed the small window.
    final mustStop =
        _isCovered || ((_userPaused || _waitsForReturn) && !_hasPlayedOnce);
    if (mustStop) _controller?.pause();
    // During a refresh the last stream can still speak up. It isn't the first
    // picture of the new one.
    if (!_streamHandedOver) return;
    // The lock screen of an iPhone says this for a player that broke too, which
    // can't play again.
    if (_isIOS && _brokeWhilePaused && !mustStop) return _reloadToPlay();
    // It had stopped and plays again, so it was started from somewhere else,
    // like the lock screen. A player that hadn't stopped yet only says once
    // more that it plays, and is about to do as the viewer asked.
    if (_paused) {
      if (!mustStop) {
        _userPaused = false;
        _waitsForReturn = false;
        _brokeWhilePaused = false;
      }
      _pendingRefreshOnResume = false;
    }
    _loading = false;
    _paused = false;
    _pausedAt = null;
    _syncPipPlaybackState(isPlaying: true);
    _isStalled = false;
    _hasPlayedOnce = true;
    _initializing = false;
    _isQualitySwitching = false;
    _stallRecoveryTimer?.cancel();
    _stallRecoveryAttempt = 0;
    if (_error != null) {
      _error = null;
      _reloadWhenLive = false;
      _scheduleOverlayHide();
    }
    _lastPlayingStart = _now();
    _playsSince ??= _lastPlayingStart;
    _scheduleHealthyPlaybackRecoveryReset(_lastPlayingStart!);
    if (_pendingQuality case final quality?) setStreamQuality(quality);
    _updateLatency();
  }

  void _onBufferingOrLoading(PlayerActivityState state) {
    if (!_isQualitySwitching && !_hasPlayedOnce && !_userPaused) {
      _loading = true;
    }
    // Track mid-stream stalls separately from initial loading. With
    // automaticallyWaitsToMinimizeStalling = false, AVPlayer silently drops
    // rate to 0 when the buffer empties. The stall timer needs this flag
    // to engage recovery on those stalls.
    if (_hasPlayedOnce) {
      _isStalled = true;
      // Ad-pod entry/exit and quality switches produce short play/buffer
      // bounces that would otherwise count toward the CDN-trouble error
      // heuristic.
      if (!_isAdBreakActive && !_isQualitySwitching) {
        _recordShortPlayBounceIfNeeded();
      }
    }
    // Clear _initializing on the first buffering event so the stall
    // recovery timer isn't permanently blocked during init stalls.
    if (_initializing && state == PlayerActivityState.buffering) {
      _initializing = false;
    }
    if (!_staysPaused && _streamHandedOver) _startStallRecoveryTimer();
  }

  void _onPlayerError(Map<String, dynamic>? eventData) {
    final errorCode = eventData?['code'] as String?;
    final isReset = errorCode == 'mediaServicesWereReset';
    // During a refresh the last stream can still break. It has no say in the
    // new one.
    if (!isReset && _controllerInitialized && !_streamHandedOver) return;

    // It had been stopped from somewhere else, like the lock screen. One that
    // breaks can also say that it stopped, but only right before. One that
    // breaks once more was told to play again, unless the phone reset it.
    final pausedAt = _pausedAt;
    _brokeWhilePaused =
        (isReset && _brokeWhilePaused) ||
        (_paused &&
            _hasPlayedOnce &&
            !_staysPaused &&
            pausedAt != null &&
            _now().difference(pausedAt) > VideoTimingConstants.pauseOfAnError);

    _loading = false;
    _paused = true;
    _syncPipPlaybackState(isPlaying: false);
    _isStalled = false;
    _initializing = false;
    _isQualitySwitching = false;
    _stallRecoveryTimer?.cancel();
    _endGoodPlayback();
    // Written for developers, so it goes in the report and not on the screen.
    final errorMessage = eventData?['message'] as String? ?? 'Playback error';
    final statusCode = eventData?['statusCode'] as int?;

    if (isReset) {
      // The player is still telling its listeners about this, and it throws
      // when one of them is taken away before it is done.
      final controller = _controller;
      scheduleMicrotask(() {
        if (_disposed || !identical(controller, _controller)) return;
        runInAction(() => _handleMediaServicesReset());
      });
      return;
    }

    if (_waitForRestart()) return;

    // 4xx on the HLS fetch means the current playback session is gone — a
    // fresh GQL token + new query params can land on a different CDN edge
    // with a working manifest. Skip the user-facing error and retry
    // immediately (handleRefresh updates _lastRefreshTime itself).
    if (_isRefusal(statusCode) && !_refreshCapReached()) {
      if (_staysPaused) {
        // Don't yank a user-paused stream back to life — the refresh would
        // reload with autoplay. Defer until they resume.
        _pendingRefreshOnResume = true;
        return;
      }
      debugPrint(
        'NativeVideoStore: $statusCode on HLS fetch, refreshing with fresh '
        'token (attempt ${_totalRefreshAttempts + 1}/${VideoTimingConstants.maxRefreshAttempts})',
      );
      _totalRefreshAttempts++;
      _handleRefresh(userInitiated: false);
      return;
    }

    // What the player holds is of no use anymore. A play press loads it afresh.
    _pendingRefreshOnResume = true;
    // No words while the app still tries by itself.
    _loading = !_staysPaused && !_hasBrokenTooOften;

    // Check stream liveness before doing anything about it — an offline channel
    // is expected to 404 and the overlay handles it.
    final generation = _initGeneration;
    updateStreamInfo(forceUpdate: true).then((_) {
      // It may play again by now.
      if (_disposed || generation != _initGeneration || !_paused) return;
      runInAction(() {
        if (_streamInfo != null) {
          _recordNativePlaybackError(
            StateError(errorMessage),
            StackTrace.current,
            'Native video player error',
            information: [
              'channel=$userLogin',
              if (errorCode != null) 'code=$errorCode',
              if (statusCode != null) 'statusCode=$statusCode',
            ],
          );
        }
        if (_isOffline) return;
        if (_lastCheckFailed || _hasBrokenTooOften) {
          _loading = false;
          _showErrorOrNoConnection(_videoStopped);
        } else if (!_staysPaused) {
          _refreshAfterError(generation);
        }
      });
    });
  }

  /// Loads a stream that broke afresh, at once the first time and later each
  /// time after that.
  void _refreshAfterError(int generation) {
    // A load that failed as well has its next try on the way.
    if (_initRetryTimer?.isActive ?? false) return;

    void refresh() {
      if (_disposed || generation != _initGeneration) return;
      if (!_paused || _staysPaused) return;
      _totalRefreshAttempts++;
      _breaks++;
      debugPrint(
        'NativeVideoStore: player error, refreshing '
        '(attempt $_breaks/${VideoTimingConstants.maxRefreshAttempts})',
      );
      _handleRefresh(userInitiated: false);
    }

    final wait = _backoffDelayRemaining();
    if (wait == Duration.zero) return refresh();
    _initRetryTimer = Timer(wait, refresh);
  }

  /// Whether a failed request was turned away (4xx). An iPhone gives AVPlayer's
  /// own numbers for it: -12660 is 403 and -12938 is 404.
  static bool _isRefusal(int? statusCode) => switch (statusCode) {
    null => false,
    -12660 || -12938 => true,
    _ => statusCode >= 400 && statusCode < 500,
  };

  /// Shows [message], unless the last check couldn't reach Twitch either. Then
  /// the connection is to blame, and the stream loads once it is back.
  void _showErrorOrNoConnection(String message) {
    _reloadWhenLive = _lastCheckFailed;
    _showErrorOverlay(
      _lastCheckFailed
          ? "Couldn't get an answer from Twitch. Frosty will keep trying."
          : message,
    );
  }

  /// Surfaces [message] on the video overlay and pins it (cancels auto-hide).
  /// Must be called inside an action context.
  void _showErrorOverlay(String message) {
    _error = message;
    _overlayVisible = true;
    _overlayTimer?.cancel();
  }

  void _recordNativePlaybackError(
    Object error,
    StackTrace stackTrace,
    String reason, {
    List<Object> information = const [],
  }) {
    try {
      FirebaseCrashlytics.instance.recordError(
        error,
        stackTrace,
        reason: reason,
        information: information,
      );
    } catch (_) {
      // Firebase may not be initialized (e.g., in tests).
    }
  }

  void _handleMediaServicesReset() {
    if (_refreshCapReached()) {
      _disposeController();
      _showErrorOverlay(_videoStopped);
      return;
    }

    if (_staysPaused) {
      // The player is orphaned either way, but don't auto-resume a stream
      // the user paused — rebuild when they tap play.
      _disposeController();
      _pendingRefreshOnResume = true;
      return;
    }

    _totalRefreshAttempts++;
    debugPrint(
      'NativeVideoStore: media services reset, rebuilding player '
      '(attempt $_totalRefreshAttempts/${VideoTimingConstants.maxRefreshAttempts})',
    );
    _disposeController();
    unawaited(_handleRefresh(userInitiated: false));
  }

  bool _refreshCapReached() =>
      _totalRefreshAttempts >= VideoTimingConstants.maxRefreshAttempts;

  bool get _hasBrokenTooOften =>
      _refreshCapReached() ||
      _breaks >= VideoTimingConstants.maxRefreshAttempts;

  void _onPaused() {
    _endGoodPlayback();
    if (!_paused) _pausedAt = _now();
    _paused = true;
    _syncPipPlaybackState(isPlaying: false);
    // A covered video that had stalled still has when the viewer comes back.
    if (!_isCovered) _isStalled = false;
    _isQualitySwitching = false;
    _stallRecoveryTimer?.cancel();

    // If the player auto-paused during startup/buffering before playing once,
    // and the user didn't explicitly pause it, force resume and trigger recovery.
    if (!_staysPaused && !_hasPlayedOnce && !_needsReloadToPlay) {
      if (!_initializing) {
        debugPrint(
          'NativeVideoStore: auto-paused before first play, triggering play',
        );
        _controller?.play();
      }
      // A new stream starts out stopped, and normally plays by itself. This
      // covers one that doesn't.
      if (_streamHandedOver) _startStallRecoveryTimer();
    }
  }

  /// The stream is over, but its channel may not be: a streamer who restarts
  /// quickly gets a new stream without ever showing as offline.
  Future<void> _onRanOut() async {
    if (_staysPaused || _isOffline) return;
    // Playing on would only repeat the last seconds.
    _pendingRefreshOnResume = true;
    if (_ranOutLately) return;

    final generation = _initGeneration;
    await updateStreamInfo(forceUpdate: true);
    if (_disposed ||
        generation != _initGeneration ||
        _isOffline ||
        _staysPaused ||
        !_paused) {
      return;
    }
    if (_lastCheckFailed) {
      _reloadWhenLive = true;
      return;
    }
    _ranOutAt = _now();
    unawaited(_handleRefresh(userInitiated: false));
  }

  /// After a stream ran out, not getting a new one is expected, and no reason
  /// for a message. The next check that says the channel is live tries again.
  bool _waitForRestart() {
    if (!_ranOutLately || _hasPlayedOnce || _isOffline || _lastCheckFailed) {
      return false;
    }
    _loading = false;
    _paused = true;
    _pendingRefreshOnResume = true;
    _reloadWhenLive = true;
    return true;
  }

  void _startStallRecoveryTimer() {
    _stallRecoveryTimer?.cancel();
    _stallRecoveryTimer = Timer(
      VideoTimingConstants.stallDetectionDelay,
      _runStallRecovery,
    );
  }

  bool get _isWaitingForVideo => _loading || _isStalled;

  Future<void> _runStallRecovery() async {
    if (_disposed || !_isWaitingForVideo || _staysPaused) return;

    // Note: recovery deliberately does NOT defer during ad breaks. Ad-pod
    // transition glitches resolve well inside the 8s stall window, attempt-1
    // recovery (seek to edge + play) is harmless mid-pod, and the native
    // ad-break flag can freeze at true when paused (the time observer that
    // re-evaluates it stops firing) — gating recovery on it deadlocks the
    // player into a permanent pause.

    // When a stream ends the HLS server stops serving segments, causing
    // the player to stall indefinitely. Skip recovery if the stream is
    // offline — the overlay handles that state.
    final generation = _initGeneration;
    await updateStreamInfo(forceUpdate: true);
    if (_disposed || generation != _initGeneration || _isOffline) {
      return;
    }

    // Twitch can take seconds to answer. Paused since then: leave it paused,
    // and when jumping to live hadn't helped, load afresh once they play.
    if (_staysPaused) {
      if (_stallRecoveryAttempt > 0) _pendingRefreshOnResume = true;
      return;
    }
    if (!_isWaitingForVideo) return;

    _stallRecoveryAttempt++;

    if (_stallRecoveryAttempt <= 1) {
      _recoverBySeekingToLiveEdge();
    } else if (_refreshCapReached()) {
      _showStallError();
    } else if (_backoffDelayRemaining() > Duration.zero) {
      // Still within the exponential backoff window — re-arm and try again.
      debugPrint('NativeVideoStore: refresh backoff pending, re-arming timer');
      _startStallRecoveryTimer();
    } else {
      _recoverByFullRefresh();
    }
  }

  void _recoverBySeekingToLiveEdge() {
    debugPrint('NativeVideoStore: stall detected, seeking to live edge');
    _controller?.seekToLiveEdge();
    _controller?.play();
    _startStallRecoveryTimer();
  }

  void _showStallError() {
    debugPrint('NativeVideoStore: max recovery attempts reached');
    final bouncing =
        _shortPlayBounceCount >= VideoTimingConstants.shortPlayLoopThreshold;
    runInAction(() {
      _loading = false;
      _showErrorOrNoConnection(
        bouncing
            ? 'The video keeps stopping. Try again in a moment, $_orSwitch'
            : 'The video is stuck. $_refresh, $_orSwitch',
      );
    });
  }

  /// If a stall arrives within [shortPlayWindow] of the last `_onPlaying`,
  /// count it as a bounce. Three bounces in a row flips the stall-error
  /// message to the CDN-trouble variant.
  void _recordShortPlayBounceIfNeeded() {
    _endGoodPlayback();
    final start = _lastPlayingStart;
    if (start == null) return;
    final elapsed = _now().difference(start);
    if (elapsed <= VideoTimingConstants.shortPlayWindow) {
      _shortPlayBounceCount++;
    } else {
      _shortPlayBounceCount = 0;
    }
    _lastPlayingStart = null;
  }

  void _scheduleHealthyPlaybackRecoveryReset(DateTime playingStartedAt) {
    _healthyPlaybackTimer?.cancel();
    _healthyPlaybackTimer = Timer(VideoTimingConstants.shortPlayWindow, () {
      if (_disposed || _isStalled || _lastPlayingStart != playingStartedAt) {
        return;
      }
      _totalRefreshAttempts = 0;
      _shortPlayBounceCount = 0;
      _lastPlayingStart = null;
    });
  }

  void _endGoodPlayback() {
    _healthyPlaybackTimer?.cancel();
    final since = _playsSince;
    _playsSince = null;
    if (since == null) return;
    if (_now().difference(since) >= VideoTimingConstants.forgivesBreaks) {
      _breaks = 0;
    }
  }

  /// How long to wait before the next stall-recovery full refresh, based on
  /// how many have already fired. Returns zero once enough time has elapsed
  /// since the last refresh, or when no refresh has happened yet.
  Duration _backoffDelayRemaining() {
    if (_lastRefreshTime == null) return Duration.zero;
    final idx = _totalRefreshAttempts.clamp(
      0,
      VideoTimingConstants.refreshBackoff.length - 1,
    );
    final required = VideoTimingConstants.refreshBackoff[idx];
    final elapsed = _now().difference(_lastRefreshTime!);
    final remaining = required - elapsed;
    return remaining > Duration.zero ? remaining : Duration.zero;
  }

  void _recoverByFullRefresh() {
    _totalRefreshAttempts++;
    debugPrint(
      'NativeVideoStore: stall persists, refreshing player '
      '(attempt $_totalRefreshAttempts/${VideoTimingConstants.maxRefreshAttempts})',
    );
    _handleRefresh(userInitiated: false);
  }

  void _startStreamInfoTimer() {
    _streamInfoTimer?.cancel();
    _streamInfoTimer = Timer.periodic(
      VideoTimingConstants.nativeStreamInfoInterval,
      (_) => updateStreamInfo(forceUpdate: true),
    );
  }

  void _stopStreamInfoTimer() {
    _streamInfoTimer?.cancel();
    _streamInfoTimer = null;
  }

  void _startLatencyPolling() {
    _latencyTimer?.cancel();
    _updateLatency();
    _latencyTimer = Timer.periodic(
      VideoTimingConstants.latencyPollingInterval,
      (_) => _updateLatency(),
    );
  }

  Future<void> _updateLatency() async {
    // Program-date-time readings jump around during stitched ad breaks —
    // skip the poll entirely (display, recovery, and chat sync all resume
    // on the next tick after the break ends).
    if (_isAdBreakActive) return;

    final seconds = await _controller?.getLatencyToLive();
    if (_disposed || seconds == null) return;
    final rounded = seconds.round();

    // Auto-recover when latency climbs too high (e.g. stream glitch,
    // temporary network issue). Normal live latency is under ~15s;
    // 30s+ means the player fell behind and needs intervention.
    // Intentionally skips the latency display update and chat delay
    // sync — both are stale at this point and will refresh after recovery.
    if (rounded >= VideoTimingConstants.highLatencyThresholdSeconds &&
        !_paused &&
        !_loading &&
        !_staysPaused) {
      // Still high after several interventions — the reading can't be
      // trusted (device clock skew) or the device genuinely can't keep up.
      // Either way, looping seeks/refreshes forever makes playback worse.
      // The counter survives refreshes and only resets on a healthy
      // reading, so a persistent condition stops recovery permanently.
      if (_highLatencyCount >= VideoTimingConstants.maxHighLatencyRecoveries) {
        return;
      }
      if (_isInPipMode || _highLatencyCount == 0) {
        // During PiP, only seek to live edge — handleRefresh() disposes
        // the controller which kills PiP.
        debugPrint(
          'NativeVideoStore: high latency (${rounded}s), seeking to live edge',
        );
        _highLatencyCount++;
        _controller?.seekToLiveEdge();
        _controller?.play();
      } else if (!_refreshCapReached() &&
          _backoffDelayRemaining() == Duration.zero) {
        debugPrint(
          'NativeVideoStore: latency still high (${rounded}s), refreshing '
          '(attempt ${_totalRefreshAttempts + 1}/${VideoTimingConstants.maxRefreshAttempts})',
        );
        _highLatencyCount++;
        _totalRefreshAttempts++;
        _handleRefresh(userInitiated: false);
      }
      // Within the refresh cap/backoff window — wait for the next poll.
      return;
    }
    // A high reading while paused or loading says nothing about whether the
    // last recovery helped.
    if (rounded < VideoTimingConstants.highLatencyThresholdSeconds) {
      _highLatencyCount = 0;
    }

    final newLatency = '${rounded}s';
    if (newLatency != _latency) {
      runInAction(() {
        _latency = newLatency;
      });
    }

    // Skip chat sync when the player isn't actively progressing against
    // the live edge — a stall/pause leaves the live edge racing ahead and
    // would inflate syncedChatDelay unbounded.
    if (_paused || _loading || _staysPaused || _isStalled) return;
    _chatLatencySync.report(seconds);
  }

  void _scheduleOverlayHide([
    Duration delay = VideoTimingConstants.overlayAutoHide,
  ]) {
    _overlayTimer?.cancel();

    if (_isInPipMode) {
      runInAction(() => _overlayVisible = true);
      return;
    }

    _overlayTimer = Timer(delay, () {
      if (_isInPipMode) return;
      runInAction(() {
        _overlayVisible = false;
      });
    });
  }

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
    } else {
      updateStreamInfo(forceUpdate: true);
      _overlayVisible = true;
      _scheduleOverlayHide();
    }
  }

  /// Whether what the player holds can't play on: it failed, or its session
  /// died while user-paused (token expiry, media services reset). Telling it
  /// to play would no-op or error.
  bool get _needsReloadToPlay => _pendingRefreshOnResume || _error != null;

  /// Loads the stream afresh because the viewer wants it to play. If they saw
  /// an error, the automatic recovery gets its tries back.
  void _reloadToPlay() {
    if (_error != null) _forgetFailures();
    _ranOutAt = null;
    _userPaused = false;
    _brokeWhilePaused = false;
    _handleRefresh(userInitiated: false);
  }

  void _forgetFailures() {
    _totalRefreshAttempts = 0;
    _shortPlayBounceCount = 0;
    _breaks = 0;
  }

  /// Plays a paused stream from live, not from where the pause began. Android's
  /// player would take that gap as the distance to keep and never catch up.
  void _playFromLive() {
    // Before the first picture there is nothing to be behind on.
    if (_hasPlayedOnce) _controller?.seekToLiveEdge();
    _controller?.play();
  }

  @override
  void handlePausePlay() {
    if (_isOffline && settingsStore.showVideo) {
      // What the player holds is over. If the channel is back, this check
      // loads it.
      _userPaused = false;
      updateStreamInfo(forceUpdate: true);
      return;
    }
    if (_needsReloadToPlay) {
      _reloadToPlay();
      return;
    }
    if (_controller == null) return;
    // An iPhone's player doesn't say that it paused while in picture in
    // picture, so _paused alone would ask for a second pause.
    if (_paused || _userPaused) {
      _userPaused = false;
      _playFromLive();
    } else {
      _userPaused = true;
      // The same goes for this pause, so the button wouldn't show it.
      if (_isIOS && _isInPipMode) runInAction(() => _paused = true);
      _controller!.pause();
    }
  }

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
  }

  @override
  @action
  Future<void> handleRefresh() => _handleRefresh(userInitiated: true);

  Future<void> _handleRefresh({required bool userInitiated}) {
    // Auto-recovery must never resume a stream the user paused — park the
    // refresh until they tap play (handlePausePlay consumes the flag). The
    // error paths set the flag themselves to preserve attempt counters;
    // this guard covers every other producer (e.g. the init-retry timer).
    if (!userInitiated && _staysPaused) {
      _pendingRefreshOnResume = true;
      return Future<void>.value();
    }

    if (userInitiated) HapticFeedback.lightImpact();

    final wasControllerInitialized = _controllerInitialized;
    runInAction(() {
      // Reset recovery cap, cooldown, and bounce counter on user-initiated
      // refresh (error was shown). Stall recovery calls this with
      // _error == null, preserving the cap.
      if (userInitiated) {
        _ranOutAt = null;
        if (_error != null) _forgetFailures();
      }
      _lastRefreshTime = _now();
      // The stream comes back as video, in the saved or an automatic quality.
      if (_isAudioOnlyMode) _allowAutoPip(true);
      // PiP state is preserved here: the light path reuses the controller
      // (flags must stay in sync with the native player) and the hard path
      // resets it via _disposeController below. _highLatencyCount survives
      // so the latency-recovery cap can stop a persistent loop; it resets
      // on the next healthy reading.
      _resetPlayerStateCommon(
        preservePipState: true,
        preserveHighLatencyCount: true,
      );
      _loading = true;
      _initializing = true;
      _initGeneration++;

      _overlayTimer?.cancel();
      _scheduleOverlayHide();
      _latencyTimer?.cancel();
      _stallRecoveryTimer?.cancel();
      _initRetryTimer?.cancel();
      _healthyPlaybackTimer?.cancel();

      if (wasControllerInitialized) return;

      // Hard refresh: controller isn't ready (init in progress or failed).
      // Tear down and rebuild from scratch.
      _isInPipMode = false;
      _lastPipWasAutomatic = false;
      _manualPipRequested = false;
      _overlayWasVisibleBeforePip = true;
      _disposeController();
      _controller = _createController();
    });

    if (wasControllerInitialized) {
      // Light refresh: reload stream on existing controller. PiP state is
      // intentionally preserved — the controller is reused, so its observable
      // PiP flags must stay in sync with the native player.
      unawaited(_reloadCurrentController());
    } else {
      unawaited(_initPlayer());
    }
    // Someone who refreshes an offline channel wants to know whether it is back,
    // however recent the last check was.
    unawaited(updateStreamInfo(forceUpdate: userInitiated && _isOffline));
    return Future<void>.value();
  }

  @override
  void requestPictureInPicture() {
    if (_isAndroid) {
      _enterAndroidPip();
    } else {
      // Skip manual PiP if the last session was auto-triggered (swipe gesture).
      // Entering manual PiP right after auto-PiP causes gray window artifacts
      // because the two PiP systems (AVPlayerViewController vs custom controller)
      // conflict on the same player.
      if (_lastPipWasAutomatic) return;
      _manualPipRequested = true;
      _controller?.enterPictureInPicture();
    }
  }

  Future<void> _enterAndroidPip() async {
    // Asking a phone without it closes the app on Android 7.
    if (!await SimplePip.isPipAvailable || _disposed) return;
    // This replaces what the phone was told about opening it by itself.
    _pip.enterPipMode(autoEnter: _mayStartPipByItself);
  }

  @override
  @action
  void togglePictureInPicture() {
    if (_isInPipMode) {
      // iOS has a programmatic exit; Android does not — the user must close
      // the PiP window themselves, so the toggle is a no-op there.
      if (_isIOS) _controller?.exitPictureInPicture();
      return;
    }
    requestPictureInPicture();
  }

  @override
  @action
  Future<void> updateStreamQualities() async {
    // Qualities are populated automatically via qualitiesStream.
  }

  @override
  @action
  Future<void> setStreamQuality(String quality) async {
    // A pick wins over the saved quality that waits for the first picture.
    _pendingQuality = null;
    final index = _availableStreamQualities.indexOf(quality);
    if (index == -1) return;
    await _setStreamQualityIndex(index);
  }

  @action
  Future<void> _setStreamQualityIndex(int index) async {
    _streamQualityIndex = index;
    final controller = _controller;
    if (controller == null) return;

    _isQualitySwitching = true;
    // A resolution-only switch never interrupts playback, so no play/pause
    // event arrives to clear the flag — expire it after a grace window or
    // it sticks for the session and disables stall classification.
    _qualitySwitchGraceTimer?.cancel();
    _qualitySwitchGraceTimer = Timer(
      VideoTimingConstants.qualitySwitchGrace,
      () {
        if (_disposed) return;
        runInAction(() => _isQualitySwitching = false);
      },
    );

    if (index == 0) {
      // 'Auto' — reset to adaptive quality
      await controller.setQuality(NativeVideoPlayerQuality.auto());
    } else {
      final qualityIndex = index - 1;
      if (qualityIndex >= 0 && qualityIndex < _qualityObjects.length) {
        await controller.setQuality(_qualityObjects[qualityIndex]);
      }
    }

    // The controller can be disposed or replaced during the platform call
    // (user backs out, chat-only toggle, media services reset).
    if (_disposed || !identical(controller, _controller)) return;

    // Toggle background PiP based on audio-only mode.
    // Only call when the mode actually changes to avoid unnecessary
    // method channel round-trips on every quality switch.
    final quality = index == 0
        ? null
        : _qualityObjects.elementAtOrNull(index - 1);
    final isAudioOnly =
        quality != null && quality.width == 0 && quality.height == 0;
    if (isAudioOnly != _isAudioOnlyMode) {
      _isAudioOnlyMode = isAudioOnly;
      _allowAutoPip(!isAudioOnly);
    }
  }

  /// Whether the phone may open picture in picture by itself when the viewer
  /// goes to another app.
  void _allowAutoPip(bool allow) {
    if (_isIOS) {
      if (allow) {
        _controller?.enableAutomaticInlinePip();
      } else {
        _controller?.disableAutomaticInlinePip();
      }
    } else if (_isAndroid && _autoPipAvailable == true) {
      _pip.setAutoPipMode(autoEnter: allow && settingsStore.showVideo);
    }
  }

  bool get _mayStartPipByItself =>
      _autoPipAvailable == true && settingsStore.showVideo && !_isAudioOnlyMode;

  void _queueOrApplyInitialQuality(String quality) {
    if (_hasPlayedOnce) {
      unawaited(setStreamQuality(quality));
    } else {
      _pendingQuality = quality;
    }
  }

  @override
  @action
  Future<void> updateStreamInfo({bool forceUpdate = false}) async {
    final result = await _streamInfoPoller.fetch(forceUpdate: forceUpdate);
    if (_disposed || result == null) return;
    runInAction(() {
      _lastCheckFailed = result.stream == null && result.offlineChannel == null;
      if (_lastCheckFailed) return;
      if (result.stream != null) {
        _streamInfo = result.stream;
        _offlineChannelInfo = null;
        if (_reloadWhenLive && settingsStore.showVideo) {
          debugPrint('NativeVideoStore: channel is live again, loading it');
          _reloadWhenLive = false;
          _handleRefresh(userInitiated: false);
        }
        return;
      }
      _overlayTimer?.cancel();
      _latencyTimer?.cancel();
      _stallRecoveryTimer?.cancel();
      _healthyPlaybackTimer?.cancel();
      _loading = false;
      // The video leaves the screen here, and its player says no more.
      _paused = true;
      _isStalled = false;
      _error = null;
      _reloadWhenLive = true;
      _latency = null;
      _streamInfo = null;
      // Twitch can be wrong, and in Android's small window the player plays on
      // without its view, where nothing can stop it anymore.
      if (_isAndroid && _isInPipMode) _controller?.pause();
      _offlineChannelInfo = result.offlineChannel;
      // Confirmed offline (transient errors returned above) — flush the
      // chat delay since there's no video to sync against.
      // Under another channel, the delay is that channel's.
      if (!_isCovered) _chatLatencySync.reset();
    });
  }

  @override
  @action
  void handleAppResume() {
    if (_isInPipMode || _isCovered) return;
    _resume();
  }

  @override
  void setCovered(bool isCovered) {
    if (_disposed || isCovered == _isCovered) return;
    _isCovered = isCovered;
    if (isCovered) {
      _stallRecoveryTimer?.cancel();
      _controller?.pause();
      return;
    }
    // The other channel turned this off as it went away.
    if (_isAndroid) _allowAutoPip(!_isAudioOnlyMode);
    runInAction(_resume);
    // Nothing watched over a stream that hung while it was covered.
    if (_isWaitingForVideo && _streamHandedOver && !_staysPaused) {
      _startStallRecoveryTimer();
    }
  }

  void _resume() {
    _waitsForReturn = false;
    _brokeWhilePaused = false;
    _highLatencyCount = 0;
    updateStreamInfo(forceUpdate: true);
    if (_userPaused || _isOffline) return;
    if (_needsReloadToPlay) {
      _reloadToPlay();
    } else if (!_initializing) {
      // The screen turning off or another app can have paused it. One that
      // still plays, like sound in the background, would only load again.
      if (_paused) {
        _playFromLive();
      } else {
        _controller?.play();
      }
    }
  }

  @override
  @action
  void handleAndroidPipChanged(bool isInPip) => _setPipActive(isInPip);

  @override
  @action
  void handleAndroidPipClosed() {
    // Even one that has stopped can be about to play, after a press on play or
    // once a call is over.
    _controller?.pause();
    if (_paused && !_loading) {
      _waitsForReturn = true;
      return;
    }
    _userPaused = true;
    if (!_loading) return;
    // It may never come. Play then loads it afresh.
    _loading = false;
    _pendingRefreshOnResume = true;
    _stallRecoveryTimer?.cancel();
  }

  /// Shared PiP enter/exit overlay state machine, driven by the Android
  /// activity callback and the iOS controller's PiP stream.
  void _setPipActive(bool isInPip) {
    if (isInPip && !_isInPipMode) {
      _overlayWasVisibleBeforePip = _overlayVisible;
      _isInPipMode = true;
      _overlayTimer?.cancel();
      _overlayVisible = true;
    } else if (!isInPip && _isInPipMode) {
      _isInPipMode = false;
      if (_overlayWasVisibleBeforePip) {
        _scheduleOverlayHide();
      } else {
        _overlayVisible = false;
      }
    }
  }

  @override
  @action
  void dispose() {
    _disposed = true;
    _streamInfoPoller.stop();

    if (_isAndroid && _autoPipAvailable == true) {
      _pip.setAutoPipMode(autoEnter: false);
    }

    _overlayTimer?.cancel();
    _stopStreamInfoTimer();
    _disposeAndroidAutoPipReaction?.call();
    _disposeVideoModeReaction?.call();
    _disposeController();
  }

  /// Tears down the native player and all of its observers. Releases the
  /// `AVPlayer`, deactivates the audio session (when this is the last player
  /// alive), and stops the PiP controller. Safe to call when no controller
  /// has been created.
  void _disposeController() {
    _latencyTimer?.cancel();
    _stallRecoveryTimer?.cancel();
    _initRetryTimer?.cancel();
    _healthyPlaybackTimer?.cancel();
    _qualitySwitchGraceTimer?.cancel();
    _pipSub?.cancel();
    _pipSub = null;
    _qualitiesSub?.cancel();
    _qualitiesSub = null;
    _adBreakSub?.cancel();
    _adBreakSub = null;
    _controller?.removeActivityListener(_onPlayerActivity);
    _controller?.dispose();
    _controller = null;
    _controllerInitialized = false;
    _initInFlight = false;
    _initGeneration++;
  }

  /// Resets the observable fields that have the same target value across
  /// "torn down for chat-only" and "fresh controller about to load". Caller
  /// sets the few fields that differ (`_loading`, `_initializing`).
  void _resetPlayerStateCommon({
    bool preservePipState = false,
    bool preserveHighLatencyCount = false,
  }) {
    _hasPlayedOnce = false;
    _streamHandedOver = false;
    _userPaused = false;
    _brokeWhilePaused = false;
    _pausedAt = null;
    _pendingRefreshOnResume = false;
    _reloadWhenLive = false;
    _paused = true;
    _isStalled = false;
    _isAdBreakActive = false;
    _restrictedStreamQualities = [];
    _isQualitySwitching = false;
    _isAudioOnlyMode = false;
    _stallRecoveryAttempt = 0;
    if (!preserveHighLatencyCount) _highLatencyCount = 0;
    _firstTimeSettingQuality = true;
    _pendingQuality = null;
    _streamQualityIndex = 0;
    _availableStreamQualities = [];
    _qualityObjects = [];
    _latency = null;
    _error = null;
    if (!preservePipState) {
      _isInPipMode = false;
      _lastPipWasAutomatic = false;
      _manualPipRequested = false;
      _overlayWasVisibleBeforePip = true;
    }
  }

  /// Resets observable display state after [_disposeController] so the UI
  /// reflects "no active player". Called only when entering chat-only mode;
  /// final disposal skips this since the store is being torn down.
  @action
  void _resetPlayerStateForChatOnly() {
    _resetPlayerStateCommon();
    _loading = false;
    _initializing = false;
    _chatLatencySync.reset();
  }

  /// Builds a brand new controller and kicks off `_initPlayer`. Used when
  /// the user toggles back to video mode after a chat-only stretch.
  @action
  void _initFreshController() {
    _resetPlayerStateCommon();
    _loading = true;
    _initializing = true;
    _controller = _createController();
    _initPlayer();
  }
}

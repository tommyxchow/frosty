/// The web player on a made-up phone, driven in the words the shared cases use.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/video/video_store.dart';
// The classes a fake web view extends are published only from here.
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import '../../../support/records.dart';
import '../../../support/test_app.dart';

const _login = 'mapletree';
const _streams = 'https://api.twitch.tv/helix/streams';
const _channels = 'https://api.twitch.tv/helix/channels';

/// The player of a channel, and everything around it.
class WebPlayer {
  WebPlayer._(this.app, this.page, this._phone);

  /// Opens the channel of `mapletree`. Nothing is on the page yet.
  ///
  /// [phone] is `iPhone` or `Android`, or null when it makes no difference.
  static Future<WebPlayer> open(
    TestApp app, {
    String? phone,
    String twitch = 'live',
    bool hasPip = true,
    bool autoPip = true,
  }) async {
    app.phone.pip
      ..isAvailable = hasPip
      ..startsByItself = autoPip;
    final page = PlayerPage();
    WebViewPlatform.instance = _WebViews(page);
    final player = WebPlayer._(app, page, phone)..twitch(twitch);
    player.store = VideoStore(
      userLogin: _login,
      userId: '2002',
      twitchApi: app.twitchApi,
      authStore: app.auth,
      settingsStore: app.settings,
      isAndroid: phone == 'Android',
      isIOS: phone == 'iPhone',
      now: app.tester.binding.clock.now,
    );
    app.onClose(() {
      // Leaving a broken page fails in its own way, which no case is about.
      page.broken = false;
      player.leave();
    });
    await player.settle();
    return player;
  }

  final TestApp app;
  final PlayerPage page;
  final String? _phone;
  late final VideoStore store;

  WidgetTester get _tester => app.tester;

  var _left = false;

  void leave() {
    if (_left) return;
    _left = true;
    store.dispose();
  }

  /// Changes what Twitch answers from now on: `live`, `offline`,
  /// `unreachable`, or `live as <title>`.
  void twitch(String state) {
    final live = state.startsWith('live');
    final title = state.startsWith('live as ')
        ? state.substring('live as '.length)
        : 'Planting a tree';
    app.http.mock
      ..onGet(
        _streams,
        (server) => state == 'unreachable'
            ? server.reply(503, <String, Object>{})
            : server.reply(
                200,
                reply([
                  if (live)
                    streamJson(userId: '2002', name: 'MapleTree', title: title),
                ]),
              ),
        queryParameters: {'user_login': _login},
      )
      ..onGet(
        _channels,
        (server) => state == 'unreachable'
            ? server.reply(503, <String, Object>{})
            : server.reply(
                200,
                reply([
                  channelJson(id: '2002', name: 'MapleTree', title: title),
                ]),
              ),
        queryParameters: {'broadcaster_id': '2002'},
      );
  }

  /// How often the app asked Twitch about the stream.
  int get streamRequests => app.http.requestsTo(_streams).length;
  int get channelRequests => app.http.requestsTo(_channels).length;

  /// Lets everything finish that needs no time to pass.
  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await _tester.pump(Duration.zero);
    }
  }

  /// Loads the player page, the way the screen does when it appears.
  Future<void> load([String? url]) async {
    unawaited(
      store.videoWebViewController.loadRequest(
        Uri.parse(url ?? store.videoUrl),
      ),
    );
    await settle();
    page
      ..start()
      ..finish();
    await settle();
  }

  /// Starts counting afresh, so a case lists only what it caused.
  void forgetSoFar() {
    page.scripts.clear();
    page.loaded.removeRange(0, page.loaded.length - 1);
    _pagesBefore = page.loaded.length;
    app.http.requests.clear();
    app.phone.system.haptics.clear();
    app.phone.pip.calls.clear();
  }

  var _pagesBefore = 0;

  /// Does one step of a shared case.
  Future<void> step(Json step) async {
    for (final MapEntry(key: what, :value) in step.entries) {
      switch (what) {
        case 'after':
          await _tester.pump(_seconds(value as num));
        case 'page says':
          _pageSays(value);
        case 'app loads':
          unawaited(
            store.videoWebViewController.loadRequest(
              Uri.parse(
                value == 'the player' ? store.videoUrl : value as String,
              ),
            ),
          );
        case 'page starts loading':
          page.start(value as String?);
        case 'page finishes loading':
          page.finish(value as String?);
        case 'page breaks':
          page.broken = value as bool;
        case 'twitch':
          twitch(value as String);
        case 'settings':
          _change(value as Json);
        case 'person':
          _countingCrashes(() => _person(value as String));
        case 'person repeatedly':
          for (final MapEntry(key: action, value: times)
              in (value as Json).entries) {
            for (var i = 0; i < (times as int); i++) {
              _person(action);
            }
          }
        case 'person picks quality':
          unawaited(store.setStreamQuality(value as String));
        case 'phone':
          _countingCrashes(() => _phoneDoes(value as String));
        case _:
          throw ArgumentError('No step called "$what"');
      }
    }
    await settle();
  }

  /// Errors nobody caught, which the app reports as crashes.
  var _crashes = 0;

  void _countingCrashes(void Function() act) {
    // Only where a case expects them, so any other error still fails its test.
    if (!page.broken) return act();
    runZonedGuarded(act, (error, stack) {
      if (error is! PlatformException) Error.throwWithStackTrace(error, stack);
      _crashes++;
    });
  }

  void _pageSays(Object? message) {
    switch (message) {
      case 'the video is playing':
        page.post('VideoPlaying', 'video playing');
      case 'the video is paused':
        page.post('VideoPause', 'video paused');
      case 'picture-in-picture started':
        page.post('PipEntered', 'pip entered');
      case 'picture-in-picture ended':
        page.post('PipExited', 'pip exited');
      case {'latency': final String latency}:
        page.post('Latency', latency);
      case {'qualities': final List<dynamic> qualities}:
        page.post('StreamQualities', jsonEncode(qualities));
      case _:
        throw ArgumentError('The page never says "$message"');
    }
  }

  void _person(String action) {
    switch (action) {
      case 'opens another channel on top':
        store.setCovered(true);
      case 'comes back from the other channel':
        store.setCovered(false);
      case 'taps the video':
        store.handleVideoTap();
      case 'long-presses the video':
        store.handleToggleOverlay();
      case 'presses play or pause':
        store.handlePausePlay();
      case 'refreshes':
        unawaited(store.handleRefresh());
      case 'opens the quality menu':
        unawaited(store.updateStreamQualities());
      case 'swipes down for picture-in-picture':
        store.requestPictureInPicture();
      case 'presses picture-in-picture':
        store.togglePictureInPicture();
      case 'leaves the channel':
        leave();
      case _:
        throw ArgumentError('No person "$action"');
    }
  }

  void _phoneDoes(String what) {
    switch (what) {
      case 'puts the app in the background':
        _tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
      case 'brings the app back':
        _tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        store.handleAppResume();
      case 'enters picture-in-picture':
        store.handleAndroidPipChanged(true);
      case 'leaves picture-in-picture':
        store.handleAndroidPipChanged(false);
      case _:
        throw ArgumentError('No phone "$what"');
    }
  }

  void _change(Json changes) {
    final settings = app.settings;
    for (final MapEntry(key: name, :value) in changes.entries) {
      switch (name) {
        case 'showVideo':
          settings.showVideo = value as bool;
        case 'showOverlay':
          settings.showOverlay = value as bool;
        case 'showLatency':
          settings.showLatency = value as bool;
        case 'autoSyncChatDelay':
          settings.autoSyncChatDelay = value as bool;
        case 'defaultToHighestQuality':
          settings.defaultToHighestQuality = value as bool;
        case _:
          throw ArgumentError('No setting "$name"');
      }
    }
  }

  /// Everything a case can check, in its words.
  Object? operator [](String what) => switch (what) {
    'loading' => store.loading,
    'paused' => store.paused,
    'controls shown' => store.overlayVisible,
    'in picture-in-picture' => store.isInPipMode,
    'title' => store.streamInfo?.title,
    'offline title' => store.offlineChannelInfo?.title,
    'qualities' => store.availableStreamQualities,
    'subscriber qualities' => store.restrictedStreamQualities,
    'quality' => store.streamQuality,
    'latency' => store.latency,
    'chat delay' => app.settings.effectiveChatDelay,
    'frosty controls on' => app.settings.showOverlay,
    'asked of the page' => page.asks,
    'pages loaded' => [
      for (final url in page.loaded.skip(_pagesBefore)) '$url',
    ],
    'stream checks' => streamRequests,
    'channel checks' => channelRequests,
    'crashes' => _crashes,
    'vibrations' => app.phone.system.haptics,
    'asked of Android' => [
      for (final call in app.phone.pip.calls) ?_androidAsk(call),
    ],
    _ => throw ArgumentError('Nothing called "$what" to check'),
  };

  static String? _androidAsk(MethodCall call) {
    final arguments = call.arguments;
    return switch (call.method) {
      'setAutoPipMode' =>
        (arguments as Map)['autoEnter'] as bool
            ? 'shrink the video when the app is left'
            : 'do not shrink the video when the app is left',
      'enterPipMode' =>
        (arguments as Map)['autoEnter'] as bool
            ? 'shrink the video now'
            : 'shrink the video now, but not when the app is left later',
      'setIsPlaying' =>
        (arguments as Map)['isPlaying'] as bool
            ? 'show a pause button'
            : 'show a play button',
      'isAutoPipAvailable' || 'isPipAvailable' => null,
      final other => other,
    };
  }

  /// Checks every line of a case's `then`.
  void check(Json then) {
    if (!then.containsKey('crashes')) expect(_crashes, 0);
    for (final MapEntry(key: what, value: expected) in then.entries) {
      expect(this[what], expected, reason: 'what differs is "$what"');
    }
    if (_phone != 'Android') {
      expect(app.phone.pip.calls, isEmpty, reason: 'only Android has this');
    }
  }
}

Duration _seconds(num seconds) =>
    Duration(milliseconds: (seconds * 1000).round());

/// The page the player is on, as the app sees it. It runs no scripts; the
/// tests in `twitch_page_test.dart` do.
class PlayerPage {
  /// The pages the app asked for, in order.
  final loaded = <Uri>[];

  /// The scripts the app sent, in order.
  final scripts = <String>[];

  /// The same scripts, each as what it asks of the page.
  List<String> get asks => [for (final script in scripts) meaningOf(script)];

  /// While true, every script fails, like on a page that is gone.
  bool broken = false;

  /// Called with each script as the app sends it.
  void Function(String script)? onScript;

  /// What the app set before the first page, for playing without a tap.
  PlatformWebViewControllerCreationParams? params;

  final _channels = <String, void Function(JavaScriptMessage)>{};
  _Navigation? _navigation;

  String? get _url => loaded.lastOrNull?.toString();

  /// Sends [message] from the page to the app's [channel].
  void post(String channel, String message) =>
      _channels[channel]!(JavaScriptMessage(message: message));

  /// The page the app asked for last, or [url], starts or finishes loading.
  void start([String? url]) => _navigation!.onStarted!(url ?? _url!);
  void finish([String? url]) => _navigation!.onFinished!(url ?? _url!);
}

/// Says in plain words what [script] asks of the page, by the one thing in it
/// that makes it do that. What the scripts really do to a page is tested in
/// `twitch_page_test.dart`.
String meaningOf(String script) {
  if (script.contains("addEventListener('playing'") ||
      script.contains('addEventListener("playing"')) {
    return 'get ready and play';
  }
  if (script.contains('createElement')) return 'hide the Twitch controls';
  if (script.contains('frosty-overlay-styles') && script.contains('remove')) {
    return 'show the Twitch controls';
  }
  if (script.contains('content-classification-gate')) {
    return 'accept the content warning';
  }
  if (script.contains('StreamQualities.postMessage')) {
    return 'list the qualities';
  }
  if (RegExp(r'inputs\[(\d+)\]\.click').firstMatch(script) case final match?) {
    return 'choose quality number ${match[1]}';
  }
  if (script.contains('_latencyTracker.init()')) return 'measure latency';
  if (script.contains('_latencyTracker?.stop()')) {
    return 'stop measuring latency';
  }
  if (script.contains('setOverlayVisible(true)')) {
    return 'keep measuring latency';
  }
  if (script.contains('setOverlayVisible(false)')) {
    return 'rest from measuring latency';
  }
  if (script.contains('buffered.end')) return 'jump to live';
  if (script.contains('_PROMISE_QUEUE = Promise.resolve()')) return 'tidy up';
  if (script.contains('exitPictureInPicture')) {
    return 'leave picture-in-picture';
  }
  if (script.contains('requestPictureInPicture')) {
    return 'enter picture-in-picture';
  }
  if (script.contains('.play()')) return 'play';
  if (script.contains('.pause()')) return 'pause';
  throw ArgumentError('Say what this script means:\n$script');
}

class _WebViews extends WebViewPlatform {
  _WebViews(this.page);

  final PlayerPage page;

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => _Controller(page..params = params);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => _Navigation(params);
}

class _Controller extends PlatformWebViewController {
  _Controller(this.page) : super.implementation(page.params!);

  final PlayerPage page;

  @override
  Future<void> loadRequest(LoadRequestParams params) async =>
      page.loaded.add(params.uri);

  @override
  Future<String?> currentUrl() async => page._url;

  @override
  Future<void> runJavaScript(String javaScript) async {
    if (page.broken) throw PlatformException(code: 'FAKE-PAGE-IS-GONE');
    page.scripts.add(javaScript);
    page.onScript?.call(javaScript);
  }

  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams channel) async =>
      page._channels[channel.name] = channel.onMessageReceived;

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async => page._navigation = handler as _Navigation;

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {
    if (javaScriptMode != JavaScriptMode.unrestricted) {
      throw ArgumentError('The player needs scripts');
    }
  }

  @override
  Future<void> setBackgroundColor(Color color) async {}
}

/// The shared fake web view says when a page finishes but not when it starts,
/// and the player depends on both.
class _Navigation extends PlatformNavigationDelegate {
  _Navigation(super.params) : super.implementation();

  PageEventCallback? onStarted;
  PageEventCallback? onFinished;

  @override
  Future<void> setOnPageStarted(PageEventCallback callback) async =>
      onStarted = callback;

  @override
  Future<void> setOnPageFinished(PageEventCallback callback) async =>
      onFinished = callback;

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback callback,
  ) async {}

  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback callback) async {}

  @override
  Future<void> setOnProgress(ProgressCallback callback) async {}

  @override
  Future<void> setOnUrlChange(UrlChangeCallback callback) async {}

  @override
  Future<void> setOnHttpError(HttpResponseErrorCallback callback) async {}

  @override
  Future<void> setOnHttpAuthRequest(HttpAuthRequestCallback callback) async {}

  @override
  Future<void> setOnSSlAuthError(SslAuthErrorCallback callback) async {}
}

/// A web view with no web in it.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
// The classes a fake web view extends are published only from here.
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

/// Replaces the phone's web view. The last call wins, so each test starts with
/// no web views.
FakeWebViews fakeWebViews() {
  final webViews = FakeWebViews._();
  WebViewPlatform.instance = webViews;
  return webViews;
}

class FakeWebViews extends WebViewPlatform {
  FakeWebViews._();

  /// Every web view the app made, oldest first.
  final all = <FakeWebView>[];

  /// The web view made last. Throws when the app hasn't made one.
  FakeWebView get latest => all.last;

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) {
    final webView = FakeWebView._(params);
    all.add(webView);
    return webView;
  }

  /// Called when the app clears the cookies of every web view.
  void Function()? onCookiesCleared;

  @override
  PlatformWebViewCookieManager createPlatformCookieManager(
    PlatformWebViewCookieManagerCreationParams params,
  ) => _Cookies(params, () => onCookiesCleared?.call());

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => _Navigation(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _WebViewWidget(params);
}

class FakeWebView extends PlatformWebViewController {
  FakeWebView._(super.params) : super.implementation();

  /// The pages the app asked for, in order.
  final loaded = <Uri>[];

  /// The scripts the app ran on the page, in order.
  final scripts = <String>[];

  /// The name the phone itself gives its web view.
  String phoneUserAgent =
      'Mozilla/5.0 (Linux; Android 12; WEB-W09 Build/HUAWEIWEB-W09; wv) '
      'AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/114.0.5735.196 '
      'Mobile Safari/537.36';

  /// The name the app gave it instead, if any.
  String? userAgent;

  /// While set, running a script on the page fails with this.
  Object? scriptError;

  /// Called with each script as the app runs it.
  void Function(String script)? onScript;

  /// Whether the page may run scripts, which it can't unless the app says so.
  bool allowsScripts = false;

  final _channels = <String, void Function(JavaScriptMessage)>{};
  _Navigation? _navigation;

  /// Sends [message] from the page to the app's [channel].
  void post(String channel, String message) =>
      _channels[channel]!(JavaScriptMessage(message: message));

  /// Moves the page to [url]. True when the app lets it.
  Future<bool> navigate(String url) async {
    final decide = _navigation?.onRequest;
    if (decide == null) return true;
    final decision = await decide(
      NavigationRequest(url: url, isMainFrame: true),
    );
    return decision == NavigationDecision.navigate;
  }

  void startPage(String url) => _navigation?.onStarted?.call(url);
  void finishPage(String url) => _navigation?.onFinished?.call(url);

  /// Loads a page all the way, start included.
  void loadPage(String url) {
    startPage(url);
    finishPage(url);
  }

  void failPage(String description) => _navigation?.onError?.call(
    WebResourceError(errorCode: -1, description: description),
  );

  @override
  Future<void> loadRequest(LoadRequestParams params) async =>
      loaded.add(params.uri);

  @override
  Future<String?> currentUrl() async => loaded.lastOrNull?.toString();

  @override
  Future<void> runJavaScript(String javaScript) async {
    if (scriptError case final error?) throw error;
    if (!allowsScripts) throw StateError('This page may not run scripts');
    scripts.add(javaScript);
    onScript?.call(javaScript);
  }

  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams channel) async =>
      _channels[channel.name] = channel.onMessageReceived;

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async => _navigation = handler as _Navigation;

  @override
  Future<void> setUserAgent(String? userAgent) async =>
      this.userAgent = userAgent;

  @override
  Future<String?> getUserAgent() async => userAgent ?? phoneUserAgent;

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async =>
      allowsScripts = javaScriptMode == JavaScriptMode.unrestricted;

  @override
  Future<void> setBackgroundColor(Color color) async {}
}

class _Cookies extends PlatformWebViewCookieManager {
  _Cookies(super.params, this._onCleared) : super.implementation();

  final void Function() _onCleared;

  @override
  Future<bool> clearCookies() async {
    _onCleared();
    return true;
  }
}

class _Navigation extends PlatformNavigationDelegate {
  _Navigation(super.params) : super.implementation();

  NavigationRequestCallback? onRequest;
  PageEventCallback? onStarted;
  PageEventCallback? onFinished;
  WebResourceErrorCallback? onError;

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback callback,
  ) async => onRequest = callback;

  @override
  Future<void> setOnPageFinished(PageEventCallback callback) async =>
      onFinished = callback;

  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback callback) async =>
      onError = callback;

  @override
  Future<void> setOnPageStarted(PageEventCallback callback) async =>
      onStarted = callback;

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

class _WebViewWidget extends PlatformWebViewWidget {
  _WebViewWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) =>
      const SizedBox.expand(key: fakeWebViewKey);
}

/// Finds a web view on screen.
const fakeWebViewKey = Key('fake web view');
Finder findWebView() => find.byKey(fakeWebViewKey);

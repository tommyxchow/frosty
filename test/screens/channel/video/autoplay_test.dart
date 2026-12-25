import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/channel/video/video_store.dart';
// Lets a fake stand in for a plugin's own class. Published only from here.
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
// The classes a fake web view extends are published only from here.
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../../../support/test_app.dart';

/// Both phones make a person tap a video before it plays, unless the app says
/// otherwise before the page loads.
void main() {
  VideoStore open(TestApp app) {
    final store = VideoStore(
      userLogin: 'mapletree',
      userId: '2002',
      twitchApi: app.twitchApi,
      authStore: app.auth,
      settingsStore: app.settings,
    );
    app.onClose(store.dispose);
    return store;
  }

  testWidgets('an iPhone plays the video by itself, inside the page', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      final phone = _IPhone();
      WebViewPlatform.instance = phone;
      open(app);

      final asked = phone.params! as WebKitWebViewControllerCreationParams;
      expect(asked.mediaTypesRequiringUserAction, isEmpty);
      expect(asked.allowsInlineMediaPlayback, isTrue);
    });
  });

  testWidgets('Android plays the video by itself', (tester) async {
    await withApp(tester, (app) async {
      final phone = _Android();
      WebViewPlatform.instance = phone;
      open(app);

      expect(phone.webView.needsTap, isFalse);
    });
  });
}

class _IPhone extends Fake
    with MockPlatformInterfaceMixin
    implements WebKitWebViewPlatform {
  PlatformWebViewControllerCreationParams? params;

  @override
  WebKitWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) {
    this.params = params;
    return _IPhoneWebView();
  }

  @override
  WebKitNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => _IPhoneNavigation();
}

class _Android extends Fake
    with MockPlatformInterfaceMixin
    implements AndroidWebViewPlatform {
  final webView = _AndroidWebView();

  @override
  AndroidWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => webView;

  @override
  AndroidNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => _AndroidNavigation();
}

class _IPhoneWebView extends _WebView implements WebKitWebViewController {}

class _AndroidWebView extends _WebView implements AndroidWebViewController {
  /// What Android does unless told otherwise.
  bool needsTap = true;

  @override
  Future<void> setMediaPlaybackRequiresUserGesture(bool require) async =>
      needsTap = require;
}

class _IPhoneNavigation extends _Navigation
    implements WebKitNavigationDelegate {}

class _AndroidNavigation extends _Navigation
    implements AndroidNavigationDelegate {}

/// Takes everything the player sets up and does nothing with it.
class _WebView extends Fake
    with MockPlatformInterfaceMixin
    implements PlatformWebViewController {
  @override
  Future<void> setBackgroundColor(Color color) async {}

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams channel) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {}

  @override
  Future<void> runJavaScript(String javaScript) async {}
}

class _Navigation extends Fake
    with MockPlatformInterfaceMixin
    implements PlatformNavigationDelegate {
  @override
  Future<void> setOnPageStarted(PageEventCallback callback) async {}

  @override
  Future<void> setOnPageFinished(PageEventCallback callback) async {}
}

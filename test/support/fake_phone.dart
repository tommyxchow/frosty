/// Stand-ins for everything the app asks of the phone.
library;

import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
// Firebase publishes its test setup only from here.
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart'
    show CoreInitializeResponse, MockFirebaseApp, TestFirebaseCoreHostApi;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
// The newer half of the package keeps its test storage in here.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
// A phone registers the picture cache's database at launch, and a test has to.
// ignore: depend_on_referenced_packages
import 'package:sqflite_platform_interface/sqflite_platform_interface.dart';

import 'fake_player.dart';
import 'fake_web_view.dart';

/// Sets up every fake at once and clears them when the test ends.
///
/// Use it when a screen or store needs several. When it needs one, call that
/// one on its own, like [fakeSecureStorage].
Future<FakePhone> fakePhone({
  Map<String, String> secureStorage = const {},
  Map<String, Object> preferences = const {},
  String appVersion = '5.2.0',
}) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  fakePreferences(preferences);
  fakePackageInfo(version: appVersion);
  fakeImageCache();
  _quiet('floating');
  _quiet('advanced_in_app_review');
  _quiet('dev.britannio.in_app_review', reply: false);
  final webViews = fakeWebViews();
  final cookies = fakeCookies();
  webViews.onCookiesCleared = () => cookies.twitchToken = null;
  return FakePhone._(
    secureStorage: fakeSecureStorage(secureStorage),
    firebase: await fakeFirebase(),
    webViews: webViews,
    player: fakePlayer(),
    cookies: cookies,
    wakelock: fakeWakelock(),
    links: fakeLinks(),
    pip: fakePip(),
    system: fakeSystem(),
  );
}

class FakePhone {
  FakePhone._({
    required this.secureStorage,
    required this.firebase,
    required this.webViews,
    required this.player,
    required this.cookies,
    required this.wakelock,
    required this.links,
    required this.pip,
    required this.system,
  });

  final FakeSecureStorage secureStorage;
  final FakeFirebase firebase;
  final FakeWebViews webViews;
  final FakePlayer player;
  final FakeCookies cookies;
  final FakeWakelock wakelock;
  final FakeLinks links;
  final FakePip pip;
  final FakeSystem system;
}

TestDefaultBinaryMessenger get _messenger {
  TestWidgetsFlutterBinding.ensureInitialized();
  return TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
}

/// Answers every call on [channel] until the test ends.
void answerChannel(
  MethodChannel channel,
  FutureOr<Object?> Function(MethodCall call) answer,
) {
  _messenger.setMockMethodCallHandler(channel, (call) async => answer(call));
  addTearDown(() => _messenger.setMockMethodCallHandler(channel, null));
}

/// Calls the app back on [channel], the way the phone does.
Future<void> callFromPhone(
  MethodChannel channel,
  String method, [
  Object? arguments,
]) async {
  await _messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(MethodCall(method, arguments)),
    (_) {},
  );
}

/// Plays the phone's side of an event stream.
class FakeEvents {
  /// Listens on the channel called [name] until the test ends.
  FakeEvents(String name, {void Function()? onListen}) {
    final channel = EventChannel(name);
    _messenger.setMockStreamHandler(
      channel,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          _sink = sink;
          onListen?.call();
        },
        onCancel: (_) {
          _sink = null;
        },
      ),
    );
    addTearDown(() => _messenger.setMockStreamHandler(channel, null));
  }

  MockStreamHandlerEventSink? _sink;

  bool get hasListener => _sink != null;

  /// Throws when the app isn't listening, since the event would be lost.
  void send(Object? event) => _sink!.success(event);
}

void _quiet(String channel, {Object? reply}) =>
    answerChannel(MethodChannel(channel), (_) => reply);

// ── Storage ──

/// Fills shared preferences with [values], and nothing else. The app itself
/// reads them the older way. The newer way, which the package that asks for
/// reviews uses, starts out empty.
void fakePreferences([Map<String, Object> values = const {}]) {
  SharedPreferences.setMockInitialValues(values);
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.empty();
  addTearDown(() => SharedPreferences.setMockInitialValues({}));
}

FakeSecureStorage fakeSecureStorage([Map<String, String> values = const {}]) {
  final storage = FakeSecureStorage._({...values});
  answerChannel(
    const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
    storage._answer,
  );
  return storage;
}

class FakeSecureStorage {
  FakeSecureStorage._(this.values);

  /// What is stored right now.
  final Map<String, String> values;

  /// While true, every read and write fails, like a locked keystore.
  bool failing = false;

  /// Entries that can't be read, like ones saved with a key the phone lost.
  final unreadable = <String>{};

  Object? _answer(MethodCall call) {
    final arguments = call.arguments as Map;
    final key = arguments['key'] as String?;
    if (failing || call.method == 'read' && unreadable.contains(key)) {
      throw PlatformException(code: 'FAKE-STORAGE-FAILURE');
    }
    switch (call.method) {
      case 'read':
        return values[key];
      case 'readAll':
        return {...values};
      case 'containsKey':
        return values.containsKey(key);
      case 'write':
        values[key!] = arguments['value'] as String;
      case 'delete':
        values.remove(key);
      case 'deleteAll':
        values.clear();
    }
    return null;
  }
}

/// Gives downloaded pictures an empty cache to live in. The pictures come from
/// `FakeSockets`.
void fakeImageCache() {
  SqflitePlatform.initWithDatabaseFactoryMethodChannel();
  // The cache keeps the first folder it is given for the whole test file.
  final folder = _cacheFolder;
  answerChannel(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (_) => folder.path,
  );
  answerChannel(
    const MethodChannel('com.tekartik.sqflite'),
    (call) => switch (call.method) {
      'getDatabasesPath' => folder.path,
      'openDatabase' => {'id': 1},
      'query' => <String, Object?>{},
      'insert' || 'update' => 1,
      _ => null,
    },
  );
  addTearDown(() {
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  });
}

final _cacheFolder = Directory(
  '${Directory.systemTemp.path}/frosty-test-$pid-${identityHashCode(Object())}',
);

// ── About the app ──

void fakePackageInfo({String version = '5.2.0', String buildNumber = '70'}) {
  PackageInfo.setMockInitialValues(
    appName: 'Frosty',
    packageName: 'com.example.frosty',
    version: version,
    buildNumber: buildNumber,
    buildSignature: '',
  );
}

// ── Firebase ──

/// Starts a fake Firebase. It stays started for the rest of the file, but each
/// call begins with an empty record.
Future<FakeFirebase> fakeFirebase() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestFirebaseCoreHostApi.setUp(_FirebaseCore());
  if (Firebase.apps.isEmpty) await Firebase.initializeApp();
  return FakeFirebase._()
    .._listen('crashlytics', 'Crashlytics', const [
      'recordError',
      'log',
      'setCustomKey',
      'setUserIdentifier',
      'setCrashlyticsCollectionEnabled',
    ])
    .._listen('analytics', 'Analytics', const [
      'logEvent',
      'setAnalyticsCollectionEnabled',
    ])
    .._listen('performance', 'Performance', const [
      'setPerformanceCollectionEnabled',
      'startHttpMetric',
      'stopHttpMetric',
    ]);
}

class _FirebaseCore extends MockFirebaseApp {
  @override
  Future<List<CoreInitializeResponse>> initializeCore() async => [
    for (final app in await super.initializeCore())
      app
        ..pluginConstants = {
          'plugins.flutter.io/firebase_crashlytics': {
            'isCrashlyticsCollectionEnabled': true,
          },
        },
  ];
}

typedef CrashReport = ({String error, String? reason, bool fatal});

class FakeFirebase {
  FakeFirebase._();

  final errors = <CrashReport>[];
  final logs = <String>[];

  /// The labels attached to later crash reports.
  final keys = <String, Object?>{};
  String? userId;

  /// Names of the analytics events sent.
  final events = <String>[];

  /// Whether each product may collect, by `crashlytics`, `analytics` and
  /// `performance`. Empty until the app says.
  final collecting = <String, bool>{};

  void _listen(String product, String title, List<String> methods) {
    for (final method in methods) {
      final channel = BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.firebase_${product}_platform_interface.'
        'Firebase${title}HostApi.$method',
        const _PigeonCodec(),
      );
      _messenger.setMockDecodedMessageHandler<Object?>(
        channel,
        (message) async => [_record(method, product, message as List? ?? [])],
      );
      addTearDown(
        () => _messenger.setMockDecodedMessageHandler<Object?>(channel, null),
      );
    }
  }

  Object? _record(String method, String product, List<Object?> arguments) {
    switch (method) {
      case 'recordError':
        final [error, _, reason, fatal, ...] = arguments.first! as List;
        errors.add((
          error: error as String,
          reason: reason as String?,
          fatal: fatal as bool,
        ));
      case 'log':
        logs.add(arguments.first! as String);
      case 'setCustomKey':
        keys[arguments[0]! as String] = arguments[1];
      case 'setUserIdentifier':
        userId = arguments.first! as String;
      case 'logEvent':
        events.add((arguments.first! as Map)['eventName'] as String);
      case 'startHttpMetric':
        return 1;
      case _ when method.endsWith('CollectionEnabled'):
        collecting[product] = arguments.first! as bool;
        if (product == 'crashlytics') return arguments.first;
    }
    return null;
  }
}

/// Reads any plugin's generated message types as plain lists, so the fakes
/// don't depend on the plugins' private classes.
class _PigeonCodec extends StandardMessageCodec {
  const _PigeonCodec();

  @override
  Object? readValueOfType(int type, ReadBuffer buffer) =>
      type >= 129 ? readValue(buffer) : super.readValueOfType(type, buffer);
}

// ── Screen, sound, touch ──

FakeWakelock fakeWakelock() {
  final wakelock = FakeWakelock._();
  const channel = BasicMessageChannel<Object?>(
    'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
    _PigeonCodec(),
  );
  _messenger.setMockDecodedMessageHandler<Object?>(channel, (message) async {
    final [toggle] = message! as List<Object?>;
    wakelock.isOn = (toggle! as List).first as bool;
    return [null];
  });
  addTearDown(
    () => _messenger.setMockDecodedMessageHandler<Object?>(channel, null),
  );
  return wakelock;
}

class FakeWakelock {
  FakeWakelock._();

  /// Whether the app is keeping the screen awake.
  bool isOn = false;
}

FakeSystem fakeSystem() {
  final system = FakeSystem._();
  answerChannel(SystemChannels.platform, system._answer);
  answerChannel(
    const MethodChannel('native_device_orientation'),
    (_) => system.heldAs,
  );
  return system;
}

/// The clipboard, vibration and rotation.
class FakeSystem {
  FakeSystem._();

  String? clipboard;

  /// Vibrations so far, like `lightImpact`.
  final haptics = <String>[];

  /// The rotations the app last allowed, like `portraitUp`. Empty means any,
  /// and null means the app never said.
  List<String>? allowedOrientations;

  /// How the system bars are shown, like `immersiveSticky`.
  String? barMode;

  /// How the phone is held: `PortraitUp`, `LandscapeLeft` and so on.
  String heldAs = 'PortraitUp';

  static String _last(Object? value) => '$value'.split('.').last;

  Object? _answer(MethodCall call) {
    switch (call.method) {
      case 'Clipboard.setData':
        clipboard = (call.arguments as Map)['text'] as String?;
      case 'Clipboard.getData':
        return clipboard == null ? null : {'text': clipboard};
      case 'Clipboard.hasStrings':
        return {'value': clipboard?.isNotEmpty ?? false};
      case 'HapticFeedback.vibrate':
        haptics.add(
          _last(call.arguments).replaceFirst('HapticFeedbackType.', ''),
        );
      case 'SystemChrome.setPreferredOrientations':
        allowedOrientations = [
          for (final each in call.arguments as List) _last(each),
        ];
      case 'SystemChrome.setEnabledSystemUIMode':
        barMode = _last(call.arguments);
    }
    return null;
  }
}

FakePip fakePip() {
  final pip = FakePip._();
  answerChannel(FakePip._channel, (call) {
    pip.calls.add(call);
    return switch (call.method) {
      'isPipAvailable' => pip.isAvailable,
      'isAutoPipAvailable' => pip.isAvailable && pip.startsByItself,
      _ => true,
    };
  });
  return pip;
}

/// Android's picture-in-picture window.
class FakePip {
  FakePip._();

  static const _channel = MethodChannel('puntito.simple_pip_mode');

  bool isAvailable = true;

  /// Whether it can open when the viewer goes home, which came later.
  bool startsByItself = true;
  final calls = <MethodCall>[];

  Future<void> enter() => callFromPhone(_channel, 'onPipEntered');
  Future<void> exit() => callFromPhone(_channel, 'onPipExited');

  /// Taps a button in the window, like `play` or `pause`.
  Future<void> tap(String action) =>
      callFromPhone(_channel, 'onPipAction', action);
}

// ── Links and cookies ──

FakeLinks fakeLinks() {
  final links = FakeLinks._();
  answerChannel(
    const MethodChannel('com.llfbandit.app_links/messages'),
    (_) => links.startedFrom,
  );
  answerChannel(const MethodChannel('plugins.flutter.io/url_launcher'), (call) {
    if (links.noBrowser) return false;
    if (call.method == 'launch') {
      final arguments = call.arguments as Map;
      links.opened.add((
        url: arguments['url'] as String,
        inApp: arguments['useWebView'] as bool,
      ));
    }
    return true;
  });
  return links;
}

/// Links into the app and out of it.
class FakeLinks {
  FakeLinks._() {
    _incoming = FakeEvents(
      'com.llfbandit.app_links/events',
      onListen: () {
        if (_started) return;
        _started = true;
        if (startedFrom case final link?) tapLink(link);
      },
    );
  }

  late final FakeEvents _incoming;
  var _started = false;

  /// The link that started the app, if one did. Like the real plugin, it goes
  /// to whoever asks for it and also to the first listener.
  String? startedFrom;

  /// While true, nothing on the phone can open a web page.
  bool noBrowser = false;

  /// Links the app opened, and whether inside the app or in the browser.
  final opened = <({String url, bool inApp})>[];

  /// Taps a link to Frosty while the app is running.
  void tapLink(String url) => _incoming.send(url);
}

FakeCookies fakeCookies() {
  final cookies = FakeCookies._();
  answerChannel(const MethodChannel('frosty/cookie_extractor'), (_) {
    if (cookies.failing) throw PlatformException(code: 'FAKE-COOKIE-FAILURE');
    return cookies.twitchToken;
  });
  return cookies;
}

/// The cookies left behind by signing in on Twitch's own page.
class FakeCookies {
  FakeCookies._();

  /// The web session token, or null when there is none.
  String? twitchToken;
  bool failing = false;
}

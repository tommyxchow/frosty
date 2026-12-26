/// Opens the real channel screen and plays the parts around it: Twitch, the
/// video player, and the finger on the glass.
library;

import 'dart:convert';

import 'package:better_native_video_player/better_native_video_player.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/main.dart' show navigatorKey;
import 'package:frosty/screens/channel/channel.dart';
import 'package:frosty/screens/channel/chat/widgets/chat_tabs.dart';
import 'package:frosty/screens/channel/video/video_overlay.dart';
import 'package:frosty/widgets/chat_input/chat_text_field.dart';
import 'package:frosty/widgets/draggable_divider.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_player.dart';
import '../../support/fake_web_view.dart';
import '../../support/records.dart';
import '../../support/test_app.dart';

/// Saved settings for the older player, which shows Twitch's own web page.
/// Without the second one the app moves everyone to the native player once.
const webPlayer = {'useNativePlayer': false, 'nativePlayerV52Migrated': true};

const tabletPortrait = Size(820, 1180);
const tabletLandscape = Size(1180, 820);

/// Says whether a channel is live. Both servers are asked by the login or the
/// id, so several channels can have different answers.
///
/// Leaving out both [stream] and [channel] makes every request fail, like a
/// phone with no network.
void answerChannelInfo(
  TestApp app, {
  Json? stream,
  Json? channel,
  String login = 'rowan',
  String id = '1001',
}) {
  app.http.mock
    ..onGet(
      'https://api.twitch.tv/helix/streams',
      (server) => stream == null && channel == null
          ? server.reply(500, <String, Object>{})
          : server.reply(200, reply([?stream])),
      queryParameters: {'user_login': login},
    )
    ..onGet(
      'https://api.twitch.tv/helix/channels',
      (server) => channel == null
          ? server.reply(500, <String, Object>{})
          : server.reply(200, reply([channel])),
      queryParameters: {'broadcaster_id': id},
    );
  for (final question in [
    {'id': id},
    {'login': login},
  ]) {
    app.http.mock.onGet(
      'https://api.twitch.tv/helix/users',
      (server) => server.reply(200, reply([userJson(id: id, login: login)])),
      queryParameters: question,
    );
  }
}

/// Lets the native player load a stream. [forSubscribers] are the qualities
/// Twitch keeps for people who subscribe.
void answerPlayback(TestApp app, {List<String> forSubscribers = const []}) {
  app.http.mock.onPost(
    'https://gql.twitch.tv/gql',
    (server) => server.reply(200, {
      'data': {
        'streamPlaybackAccessToken': {
          'value': jsonEncode({
            'chansub': {'restricted_bitrates': forSubscribers},
          }),
          'signature': 'FAKE-SIGNATURE',
        },
      },
    }),
    data: Matchers.any,
  );
}

/// Every call the app made to rotate the phone, show its bars or draw a player,
/// in order.
class SystemCalls {
  SystemCalls() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.allMessagesHandler = (channel, handler, message) {
      if (channel == SystemChannels.platform.name) {
        _record(SystemChannels.platform.codec.decodeMethodCall(message));
      }
      if (channel == 'native_device_orientation') {
        final call = const StandardMethodCodec().decodeMethodCall(message);
        asksHowItIsHeld = (call.arguments as Map)['useSensor'] == true;
      }
      if (channel == SystemChannels.platform_views.name) {
        _recordView(
          SystemChannels.platform_views.codec.decodeMethodCall(message),
        );
      }
      return handler?.call(message) ??
          messenger.delegate.send(channel, message);
    };
    addTearDown(() => messenger.allMessagesHandler = null);
  }

  /// Each set of rotations the app allowed. An empty one allows any.
  final rotations = <List<String>>[];

  /// `hidden` or `shown`, one for each time the app said so.
  final bars = <String>[];

  /// Whether the app last asked how the phone is really held, which a rotation
  /// lock doesn't change. Null means it never asked.
  bool? asksHowItIsHeld;

  /// How many times the phone was asked to draw a native player from nothing.
  var playerViews = 0;

  void _recordView(MethodCall call) {
    if (call.method != 'create') return;
    if ((call.arguments as Map)['viewType'] == 'native_video_player') {
      playerViews++;
    }
  }

  void _record(MethodCall call) {
    switch (call.method) {
      case 'SystemChrome.setPreferredOrientations':
        rotations.add([
          for (final each in call.arguments as List) '$each'.split('.').last,
        ]);
      case 'SystemChrome.setEnabledSystemUIMode':
        bars.add(
          '${call.arguments}'.endsWith('immersiveSticky') ? 'hidden' : 'other',
        );
      case 'SystemChrome.setEnabledSystemUIOverlays':
        bars.add((call.arguments as List).isEmpty ? 'hidden' : 'shown');
    }
  }
}

/// A person on the channel screen.
class ChannelScreen {
  ChannelScreen(this.tester, this.app, {this.phone});

  final WidgetTester tester;
  final TestApp app;

  /// `ios` or `android`, or null when it makes no difference.
  final String? phone;
  late final system = SystemCalls();

  /// Opens [name]'s channel from a home screen, the way a tap on a stream does.
  ///
  /// Twitch's answers have to be in place first, from [answerChannelInfo].
  Future<void> open({
    Size size = phonePortrait,
    String id = '1001',
    String name = 'Rowan',
    String? login,
    List<String> forSubscribers = const [],
  }) async {
    system;
    answerPlayback(app, forSubscribers: forSubscribers);
    await app.show(
      const Scaffold(body: Center(child: Text('Home'))),
      size: size,
    );
    await openAnother(id: id, name: name, login: login);
  }

  /// Opens a channel on top of whatever is there.
  Future<void> openAnother({
    required String id,
    required String name,
    String? login,
  }) async {
    navigatorKey.currentState!
        .push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: VideoChat.routeName),
            builder: (_) => VideoChat(
              userId: id,
              userName: name,
              userLogin: login ?? name.toLowerCase(),
              operatingSystem: phone,
            ),
          ),
        )
        .ignore();
    await settle();
  }

  /// Lets answers arrive and short animations finish. Moves the app's clock by
  /// half a second.
  Future<void> settle() async {
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.value());
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 500));
  }

  bool get _isWeb => !app.settings.useNativePlayer;

  /// Lets [time] pass in small steps, so that what follows an animation can
  /// follow.
  Future<void> wait(Duration time) async {
    const step = Duration(milliseconds: 100);
    for (var passed = Duration.zero; passed < time; passed += step) {
      await tester.pump(step);
    }
  }

  /// Starts the player and waits until a live video plays. [qualities] are the
  /// ones it finds in the stream.
  Future<void> play({List<String> qualities = const []}) async {
    if (!_isWeb) {
      app.phone.player.answers['getAvailableQualities'] = [
        for (final label in qualities)
          {
            'label': label,
            'url': 'https://example.com/$label.m3u8',
            // How the phone's player describes a quality with no picture.
            if (label == 'Audio Only') ...{'width': 0, 'height': 0},
          },
      ];
      await tester.pump(FakePlayer.startUp);
      app.phone.player.report('isInitialized');
    }
    await tester.pumpUntil(
      () =>
          (overlay.evaluate().isEmpty || seesText('Planting a tree')) &&
          (_isWeb || app.phone.player.playing != null),
      waitingFor: 'the stream to load',
    );
    if (_isWeb && qualities.isNotEmpty) {
      app.phone.webViews.latest.post('StreamQualities', jsonEncode(qualities));
    }
    report(playing: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Has the player say that the video plays, or that it is paused.
  void report({required bool playing}) => _isWeb
      ? app.phone.webViews.latest.post(
          playing ? 'VideoPlaying' : 'VideoPause',
          '',
        )
      : app.phone.player.report(playing ? 'play' : 'pause');

  /// Has the video break until the app has used up its own tries. The last
  /// picture is still there then, unless [showsPicture] is false.
  Future<void> breakForGood({bool showsPicture = true}) async {
    final player = app.phone.player;
    for (var tries = 1; tries <= 3; tries++) {
      final loads = player.callsTo('load').length;
      player.report('error', {'statusCode': 404});
      await tester.pumpUntil(
        () => player.callsTo('load').length > loads,
        waitingFor: 'try $tries of the app itself',
      );
      await settle();
    }
    if (showsPicture) {
      report(playing: true);
      await tester.pump();
    }
    player.report('error', {'message': 'The decoder broke.'});
    await settle();
  }

  /// Waits until the app is sure that nobody is live. It asks twice, two
  /// seconds apart, before it asks for the offline channel.
  Future<void> waitUntilOffline() async {
    const channels = 'https://api.twitch.tv/helix/channels';
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpUntil(
      () => app.http.requestsTo(channels).isNotEmpty,
      waitingFor: 'the app to ask for the offline channel',
    );
    await settle();
  }

  bool seesText(String text) => isSeen(find.text(text));

  /// Whether a person can see [what]: it is there, and nothing around it has
  /// faded it out or put it away.
  bool isSeen(Finder what) => what.evaluate().any((element) {
    for (
      RenderObject? each = element.renderObject;
      each != null;
      each = each.parent
    ) {
      final gone = switch (each) {
        RenderAnimatedOpacity(:final opacity) => opacity.value == 0,
        RenderOpacity(:final opacity) => opacity == 0,
        RenderOffstage(:final offstage) => offstage,
        _ => false,
      };
      if (gone) return false;
    }
    return true;
  });

  // ── What is where ──

  Finder get overlay => find.byType(VideoOverlay);
  Finder get chat => find.byType(ChatTabs);
  Finder get divider => find.byType(DraggableDivider);
  Finder get spinner => find.descendant(
    of: find.byType(VideoChat),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is CircularProgressIndicator && widget.color == Colors.white38,
    ),
  );

  /// The picture itself, from whichever player is showing it.
  Finder get video => find.byWidgetPredicate(
    (widget) => widget.key == fakeWebViewKey || widget is NativeVideoPlayer,
  );

  /// Whether the buttons over the video show and can be tapped.
  ///
  /// A button that can be tapped but not seen, or the other way round, is
  /// never right.
  bool get hasControls {
    final button = find.descendant(
      of: overlay,
      matching: find.byTooltip('Refresh'),
    );
    final canTap = button.hitTestable().evaluate().isNotEmpty;
    expect(isSeen(button), canTap, reason: 'seen and tappable go together');
    return canTap;
  }

  // ── What a person does ──

  /// A place on the video with no button, just under the title. The controls
  /// take touches there whether the video plays or not.
  Offset get emptySpot {
    final box = tester.getRect(overlay.evaluate().isEmpty ? video : overlay);
    return Offset(box.left + box.width * 0.3, box.top + 80);
  }

  /// A place without a button halfway down the video.
  Offset get middle => Offset(emptySpot.dx, tester.getCenter(video).dy);

  /// Taps the video away from any button.
  Future<void> tapVideo() async {
    await tester.tapAt(emptySpot);
    // Sideways, one tap waits to see if a second follows.
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 250));
  }

  /// Taps twice at [spot], or away from any button.
  Future<void> doubleTapVideo({Offset? spot}) async {
    spot ??= emptySpot;
    await tester.tapAt(spot);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(spot);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 250));
  }

  Future<void> holdVideo() async {
    await tester.longPressAt(emptySpot);
    await tester.pump(const Duration(milliseconds: 250));
  }

  Future<void> tapButton(String tooltip) async {
    await tester.tap(find.byTooltip(tooltip).hitTestable());
    await wait(const Duration(milliseconds: 500));
  }

  bool get hasEmoteMenu => seesText('Recent');

  /// Opens the emote menu. Someone has to be signed in.
  Future<void> openEmoteMenu() async {
    await connectChat();
    await tapButton('Emote menu');
    expect(hasEmoteMenu, isTrue);
  }

  /// Taps the text field, which brings up the keyboard. Someone has to be
  /// signed in.
  Future<void> openKeyboard() async {
    await connectChat();
    await tester.tap(find.byType(ChatTextField));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
  }

  /// Has Twitch let the app into the chat.
  Future<void> connectChat() async {
    await tester.pumpUntil(
      () => app.sockets.chat.connections.isNotEmpty,
      waitingFor: 'the chat to connect',
    );
    final server = app.sockets.chat.latest;
    server.send(':tmi.twitch.tv 001 willow :Welcome, GLHF!\r\n');
    await tester.pumpUntilCaughtUp(server);
    await tester.pump();
  }

  /// Uses the phone's own back gesture or button.
  Future<void> goBack() async {
    await tester.binding.handlePopRoute();
    await wait(const Duration(seconds: 1));
  }

  /// Turns the phone, or resizes the window.
  Future<void> resize(Size size) async {
    tester.view.physicalSize = size;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }
}

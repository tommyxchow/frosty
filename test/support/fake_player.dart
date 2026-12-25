/// The phone's own video player, with no video.
library;

import 'package:flutter/services.dart';

import 'fake_phone.dart';

/// Replaces the native player, and the views Android draws it in.
FakePlayer fakePlayer() {
  final player = FakePlayer._();
  answerChannel(const MethodChannel('native_video_player'), player._answer);
  answerChannel(SystemChannels.platform_views, player._answerView);
  return player;
}

class FakePlayer {
  FakePlayer._();

  /// Everything the app asked the player to do, in order.
  final calls = <MethodCall>[];

  /// What the player answers, by method name. A `PlatformException` here is
  /// thrown instead.
  final answers = <String, Object?>{
    'getAvailableQualities': <Object?>[],
    'getLatencyToLive': null,
    'isPictureInPictureAvailable': true,
    'enterPictureInPicture': true,
    'exitPictureInPicture': true,
  };

  FakeEvents? _view;
  FakeEvents? _controller;

  Iterable<MethodCall> callsTo(String method) =>
      calls.where((call) => call.method == method);

  /// The address the player was last told to play, if any.
  String? get playing =>
      (callsTo('load').lastOrNull?.arguments as Map?)?['url'] as String?;

  /// How long after its view appears the app starts to hear from the player.
  /// Pump this before the first [report].
  static const startUp = Duration(milliseconds: 10);

  /// Whether the app is ready to hear from the player.
  bool get isListening => _view?.hasListener ?? false;

  /// Reports [event] from the player, like `play`, `pause`, `buffering`,
  /// `error` or `adBreakChanged`, with its [details].
  void report(String event, [Map<String, Object?> details = const {}]) =>
      _view!.send({'event': event, ...details});

  /// Reports that picture-in-picture started or stopped.
  void reportPip({required bool started}) =>
      _controller!.send({'event': started ? 'pipStart' : 'pipStop'});

  Object? _answer(MethodCall call) {
    calls.add(call);
    final answer = answers[call.method];
    if (answer is PlatformException) throw answer;
    return answer;
  }

  Object? _answerView(MethodCall call) {
    if (call.method != 'create') return null;
    final view = call.arguments as Map;
    if (view['viewType'] != 'native_video_player') return null;

    final params =
        const StandardMessageCodec().decodeMessage(
              ByteData.sublistView(view['params'] as Uint8List),
            )
            as Map;
    _view = FakeEvents('native_video_player_${view['id']}');
    _controller = FakeEvents(
      'native_video_player_controller_${params['controllerId']}',
    );
    return null;
  }
}

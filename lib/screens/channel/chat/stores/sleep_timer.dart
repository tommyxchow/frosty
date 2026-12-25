import 'dart:async';

import 'package:mobx/mobx.dart';

/// Counts down to when the app leaves the channel.
///
/// It belongs to the open channel and not to one chat, so it goes on when the
/// chat it was set in closes, and every chat shows it.
class SleepTimer {
  SleepTimer({this.stopVideo});

  /// Stops the video when the time is up. Leaving the channel does that too,
  /// but a locked phone draws nothing, so the page would stay open and play on.
  final void Function()? stopVideo;

  static const _step = Duration(seconds: 1);

  Timer? _timer;
  final _timeLeft = Observable(Duration.zero);

  /// Zero when no timer is running.
  Duration get timeLeft => _timeLeft.value;
  bool get isRunning => timeLeft > Duration.zero;

  /// Starts over when a timer is already running.
  void start(Duration duration, {required void Function() onFinished}) {
    cancel();
    _setTimeLeft(duration);
    _timer = Timer.periodic(_step, (_) {
      if (timeLeft > _step) return _setTimeLeft(timeLeft - _step);

      cancel();
      stopVideo?.call();
      onFinished();
    });
  }

  void cancel() {
    _timer?.cancel();
    _setTimeLeft(Duration.zero);
  }

  void dispose() => _timer?.cancel();

  void _setTimeLeft(Duration timeLeft) =>
      runInAction(() => _timeLeft.value = timeLeft);
}

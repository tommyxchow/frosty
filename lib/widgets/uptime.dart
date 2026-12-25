import 'package:frosty/services/shared_timer_service.dart';
import 'package:material_ui/material_ui.dart';

/// A widget that displays a timer representing the time since the given start time.
/// Uses a shared timer service to keep all uptime displays synchronized.
class Uptime extends StatefulWidget {
  final String startTime;
  final TextStyle? style;

  const Uptime({super.key, required this.startTime, this.style});

  @override
  State<Uptime> createState() => _UptimeState();
}

class _UptimeState extends State<Uptime> {
  late final SharedTimerService _timerService;

  @override
  void initState() {
    super.initState();
    _timerService = SharedTimerService.instance;
    _timerService.addListener(_onTick);
  }

  void _onTick() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final uptime = _timerService.currentTime.difference(
      DateTime.parse(widget.startTime),
    );

    return Text(
      // Below zero, the phone's clock is behind Twitch's.
      (uptime.isNegative ? Duration.zero : uptime).toString().split('.')[0],
      style: widget.style?.copyWith(
        fontFeatures: [const FontFeature.tabularFigures()],
      ),
    );
  }

  @override
  void dispose() {
    _timerService.removeListener(_onTick);
    super.dispose();
  }
}

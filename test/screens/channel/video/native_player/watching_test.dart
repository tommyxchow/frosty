import '../../../../support/cases.dart';
import 'runner.dart';

void main() {
  runWidgetCases('player/native_latency', actOut);
  runWidgetCases('player/native_quality', actOut);
  runWidgetCases('player/native_pause', actOut);
  runWidgetCases('player/native_controls', actOut);
  runWidgetCases('player/native_picture_in_picture', actOut);
  runWidgetCases('player/native_leaving', actOut);
}

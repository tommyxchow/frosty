import '../../../../support/cases.dart';
import 'runner.dart';

void main() {
  runWidgetCases('player/native_start', actOut);
  runWidgetCases('player/native_errors', actOut);
  runWidgetCases('player/native_stalls', actOut);
  runWidgetCases('player/native_offline', actOut);
}

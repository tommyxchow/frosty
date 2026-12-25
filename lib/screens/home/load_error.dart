import 'dart:io';

import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/widgets/alert_message.dart';
import 'package:material_ui/material_ui.dart';

/// Puts into words why [what], like `streams`, failed to load.
String describeLoadError(Object error, String what) {
  debugPrint('Loading $what failed: $error');
  return switch (error) {
    SocketException() => 'Unable to connect to Twitch',
    ApiException(:final message) => message,
    _ => 'Something went wrong loading $what',
  };
}

/// Says at the bottom of the screen that a reload failed. It takes the place of
/// the message before it, since several lists can fail one after another.
void showLoadError(BuildContext context, String error) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: AlertMessage(message: error, centered: false)),
    );
}

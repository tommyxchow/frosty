import 'dart:io';

import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/widgets/alert_message.dart';
import 'package:material_ui/material_ui.dart';

/// Puts into words why [what], like `streams`, failed to load.
String describeLoadError(Object error, String what) {
  debugPrint('Loading $what failed: $error');
  return switch (error) {
    SocketException() =>
      "Couldn't connect to Twitch. "
          'Check your internet connection.',
    // The dialog says why.
    LoginEndedException() => "Couldn't load $what",
    ApiException(:final message) => message,
    _ => "Couldn't load $what",
  };
}

/// Asks again for what failed to load. It rests while the answer is on its way.
class RetryButton extends StatelessWidget {
  final bool isLoading;
  final VoidCallback onPressed;

  const RetryButton({
    super.key,
    required this.isLoading,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: isLoading ? null : onPressed,
    child: const Text('Try again'),
  );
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

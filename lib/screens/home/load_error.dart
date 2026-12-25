import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:frosty/apis/base_api_client.dart';

/// Puts into words why [what], like `streams`, failed to load.
String describeLoadError(Object error, String what) {
  debugPrint('Loading $what failed: $error');
  return switch (error) {
    SocketException() => 'Unable to connect to Twitch',
    ApiException(:final message) => message,
    _ => 'Something went wrong loading $what',
  };
}

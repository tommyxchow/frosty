import 'dart:io';

import 'package:dio/dio.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:mobx/mobx.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Sends [error] to Crashlytics without its message.
///
/// A message can quote the address, header, or body it failed on, so a report
/// gets the error's type, its code, and its stack trace instead. [reason] and
/// [information] are sent as they are, so never build them from an error.
void reportError(
  Object error,
  StackTrace? stack, {
  String? reason,
  Iterable<String> information = const [],
  bool fatal = false,
}) {
  try {
    FirebaseCrashlytics.instance.recordError(
      _describe(error),
      stack,
      reason: reason,
      information: information,
      fatal: fatal,
    );
  } catch (_) {
    // Firebase may not be initialized (e.g., in tests).
  }
}

/// [reportError] for an error the framework caught. The extra details it
/// collects, like the address of an image, are only printed in a debug build.
void reportFlutterError(FlutterErrorDetails details, {required bool fatal}) {
  FlutterError.presentError(details);
  FirebaseCrashlytics.instance.recordError(
    _describe(details.exception),
    details.stack,
    reason: details.context
        ?.toStringDeep(minLevel: DiagnosticLevel.info)
        .trim(),
    printDetails: false,
    fatal: fatal,
  );
}

/// A code like `LOAD_ERROR` or `channel-error`.
final _plainCode = RegExp(r'^[A-Za-z _-]{1,40}$');

String _describe(Object error) => switch (error) {
  // Dart and Flutter write these from types, numbers, and widget names.
  TypeError() || RangeError() => '$error',
  FlutterError() => '$error'.split('\n').first,
  // These only wrap the error that matters.
  MobXCaughtException(:final exception) => _describe(exception),
  WebSocketChannelException(:final inner?) => _describe(inner),
  SocketException(:final osError?) ||
  TlsException(:final osError?) => '${error.runtimeType} $osError',
  ApiException(:final statusCode?) => '${error.runtimeType} $statusCode',
  DioException(:final type) => 'DioException ${type.name}',
  // Some plugins put a whole message where the code goes.
  PlatformException(:final code) when _plainCode.hasMatch(code) =>
    'PlatformException $code',
  _ => '${error.runtimeType}',
};

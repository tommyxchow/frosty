import 'package:dio/dio.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

/// Common type aliases to reduce repetition
typedef JsonMap = Map<String, dynamic>;
typedef JsonList = List<dynamic>;
typedef QueryParams = Map<String, dynamic>;
typedef ApiHeaders = Map<String, String>;

/// Custom API exceptions for better error handling
class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final DioExceptionType? type;

  const ApiException(this.message, [this.statusCode, this.type]);

  @override
  String toString() =>
      'ApiException${statusCode == null ? '' : ' $statusCode'}: $message';
}

class NetworkException extends ApiException {
  const NetworkException(String message)
    : super(message, null, DioExceptionType.connectionError);
}

class TimeoutException extends ApiException {
  const TimeoutException(String message)
    : super(message, null, DioExceptionType.connectionTimeout);
}

class ServerException extends ApiException {
  const ServerException(String message, int statusCode)
    : super(message, statusCode, DioExceptionType.badResponse);
}

class BadRequestException extends ApiException {
  const BadRequestException(super.message);
}

class NotFoundException extends ApiException {
  const NotFoundException(String message)
    : super(message, 404, DioExceptionType.badResponse);
}

class UnauthorizedException extends ApiException {
  const UnauthorizedException(String message)
    : super(message, 401, DioExceptionType.badResponse);
}

/// Twitch refused a request because the login it came with has ended. A dialog
/// already says so, so whoever asked needs no message of their own.
class LoginEndedException extends UnauthorizedException {
  const LoginEndedException() : super('Twitch ended your login.');
}

/// The part of an address that is safe to put in a report. What comes after it
/// can hold the client secret, a token or who someone is.
Uri withoutQuery(Uri uri) => Uri(
  scheme: uri.scheme,
  host: uri.host,
  port: uri.hasPort ? uri.port : null,
  path: uri.path,
);

/// Base API client to eliminate code duplication across API services
abstract class BaseApiClient {
  final Dio _dio;
  final String baseUrl;

  const BaseApiClient(this._dio, this.baseUrl);

  /// Who answers here, as the messages of an [ApiException] call it.
  String get service => 'Twitch';

  /// Builds the full URL, handling both relative endpoints and full URLs
  String _buildUrl(String endpoint) {
    // If endpoint is already a full URL (starts with http:// or https://), use it as-is
    if (endpoint.startsWith('http://') || endpoint.startsWith('https://')) {
      return endpoint;
    }
    // Otherwise, concatenate with base URL
    return '$baseUrl$endpoint';
  }

  /// Generic GET request with common error handling
  Future<T> get<T>(
    String endpoint, {
    QueryParams? queryParameters,
    ApiHeaders? headers,
    CancelToken? cancelToken,
  }) async {
    try {
      final url = _buildUrl(endpoint);
      final response = await _dio.get(
        url,
        queryParameters: queryParameters,
        options: Options(headers: headers),
        cancelToken: cancelToken,
      );
      return readReply<T>(() => response.data as T);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// Generic POST request with common error handling
  Future<T> post<T>(
    String endpoint, {
    dynamic data,
    QueryParams? queryParameters,
    ApiHeaders? headers,
    CancelToken? cancelToken,
  }) async {
    try {
      final url = _buildUrl(endpoint);
      final response = await _dio.post(
        url,
        data: data,
        queryParameters: queryParameters,
        options: Options(headers: headers),
        cancelToken: cancelToken,
      );
      return readReply<T>(() => response.data as T);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// Generic PUT request with common error handling
  Future<T> put<T>(
    String endpoint, {
    dynamic data,
    QueryParams? queryParameters,
    ApiHeaders? headers,
    CancelToken? cancelToken,
  }) async {
    try {
      final url = _buildUrl(endpoint);
      final response = await _dio.put(
        url,
        data: data,
        queryParameters: queryParameters,
        options: Options(headers: headers),
        cancelToken: cancelToken,
      );
      return readReply<T>(() => response.data as T);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// Generic DELETE request with common error handling
  Future<T> delete<T>(
    String endpoint, {
    QueryParams? queryParameters,
    ApiHeaders? headers,
    CancelToken? cancelToken,
  }) async {
    try {
      final url = _buildUrl(endpoint);
      final response = await _dio.delete(
        url,
        queryParameters: queryParameters,
        options: Options(headers: headers),
        cancelToken: cancelToken,
      );
      return readReply<T>(() => response.data as T);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// Runs [read] on a reply. One that isn't what [read] expects, like the
  /// sign-in page of a hotel network, becomes an [ApiException] that callers
  /// can handle like any other failure.
  R readReply<R>(R Function() read) {
    try {
      return read();
    } on ApiException {
      rethrow;
    } catch (e, stack) {
      if (kDebugMode) debugPrint('Unreadable reply: $e');
      Error.throwWithStackTrace(
        ApiException(
          "Frosty couldn't read $service's answer. Try again later.",
        ),
        stack,
      );
    }
  }

  /// Check if response indicates success (useful for status-only operations)
  bool isSuccessResponse(Response response) {
    return response.statusCode != null &&
        response.statusCode! >= 200 &&
        response.statusCode! < 300;
  }

  /// Converts DioException to appropriate ApiException subtype
  ApiException _handleError(DioException error) {
    if (error.error case final LoginEndedException ended) return ended;

    final exception = switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.transformTimeout => TimeoutException(
        'No answer from $service. Try again in a moment.',
      ),
      DioExceptionType.connectionError => NetworkException(
        "Couldn't connect to $service. "
        'Check your internet connection.',
      ),
      DioExceptionType.badResponse => _handleHttpError(error),
      DioExceptionType.cancel => ApiException('Request was cancelled'),
      DioExceptionType.badCertificate => ApiException(
        "Couldn't connect to $service securely. Try another network.",
      ),
      DioExceptionType.unknown => ApiException(
        "Couldn't get an answer from $service. Try again.",
      ),
    };

    // Record server errors and unexpected failures to Crashlytics.
    // Skip timeouts, network errors (normal offline conditions), 401s, and cancellations.
    if (exception is ServerException ||
        error.type == DioExceptionType.unknown ||
        error.type == DioExceptionType.badCertificate) {
      try {
        FirebaseCrashlytics.instance.recordError(
          exception,
          error.stackTrace,
          reason:
              '${error.requestOptions.method} '
              '${withoutQuery(error.requestOptions.uri)}',
        );
      } catch (_) {
        // Firebase may not be initialized (e.g., in tests).
      }
    }

    return exception;
  }

  /// Handles HTTP status code errors with specific exception types
  ApiException _handleHttpError(DioException error) {
    final statusCode = error.response?.statusCode;
    final responseData = error.response?.data;

    // Extract error message from server response
    String? serverMessage;
    if (responseData is JsonMap) {
      serverMessage = [
        responseData['message'],
        responseData['error'],
        responseData['error_description'],
      ].whereType<String>().firstOrNull;
    }

    final refused = '$service refused this without saying why.';
    final broken = '$service has a problem right now. Try again later.';

    switch (statusCode) {
      case 400:
        return BadRequestException(serverMessage ?? refused);
      case 401:
        return UnauthorizedException(
          "$service didn't allow this. Try again, or log in.",
        );
      case 403:
        return ApiException("$service says you're not allowed to do this.");
      case 404:
        return NotFoundException(
          serverMessage ?? "$service couldn't find this.",
        );
      case 409:
        return ApiException(
          'Someone else was changing this at the same time. Try again.',
        );
      case 422:
        return ApiException(serverMessage ?? refused);
      case 429:
        return ApiException(
          '$service got too many requests. Try again in a moment.',
        );
      case 500 || 502 || 503 || 504:
        return ServerException(broken, statusCode!);
      // The rest of the 4xx are about the request too, not a broken server.
      case final int status when status >= 400 && status < 500:
        return ApiException(serverMessage ?? refused, status);
      default:
        return ServerException(serverMessage ?? broken, statusCode ?? 500);
    }
  }
}

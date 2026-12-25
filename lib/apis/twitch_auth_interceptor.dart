import 'package:dio/dio.dart';
import 'package:frosty/addresses.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';

/// Dio interceptor that automatically adds Twitch authentication headers
/// to requests targeting Twitch API endpoints.
class TwitchAuthInterceptor extends Interceptor {
  final AuthStore _authStore;

  const TwitchAuthInterceptor(this._authStore);

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    // Checking and getting a token happens at the other address, so that goes
    // through. Almost always there is no check, and nothing to wait for.
    if ('${options.uri}'.startsWith(twitchHelixUrl)) {
      var hasWaited = false;
      while (_authStore.tokenCheck != null) {
        await _authStore.tokenCheck;
        hasWaited = true;
      }
      // One try is enough for all that waited.
      if (_authStore.token == null && !hasWaited) {
        await _authStore.fetchMissingGuestToken();
      }
      // Twitch would refuse it, which looks like a sign-in that ran out.
      if (_authStore.token == null) {
        return handler.reject(
          DioException.connectionError(
            requestOptions: options,
            reason: 'There is no token to ask Twitch with',
          ),
        );
      }
    }

    // Check if this is a Twitch API request that needs authentication
    if (_shouldAddTwitchHeaders(options.uri)) {
      // A request that brings its own token keeps it, like the check of a new
      // sign-in, which isn't the current one yet.
      _authStore.headersTwitch.forEach(
        (name, value) => options.headers.putIfAbsent(name, () => value),
      );
    }

    handler.next(options);
  }

  /// Determines if the request URL is for a Twitch API endpoint that requires authentication
  bool _shouldAddTwitchHeaders(Uri uri) {
    final url = uri.toString();

    // Add headers for Twitch Helix API and OAuth endpoints
    return url.startsWith(twitchHelixUrl) ||
        url.startsWith(twitchOAuthUrl);
  }
}

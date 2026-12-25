/// A small Twitch that knows its accounts, so what the app gets back depends on
/// the token it really sent.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../support/fake_http.dart';
import '../../../support/records.dart';

/// Stands in front of [FakeHttp] and answers everything about accounts. Other
/// requests go on to `http.mock`.
class FakeTwitch implements HttpClientAdapter {
  /// [accounts] is what each token stands for, like
  /// `{"FAKE-WILLOW": {"id": "9001", "name": "Willow", "permissions": []}}`.
  /// A token without an id is a guest's.
  FakeTwitch(
    FakeHttp http, {
    Map<String, dynamic> accounts = const {},
    List<String> guestTokens = const ['FAKE-NEW-GUEST'],
    List<List<Json>> blockedPages = const [],
    List<dynamic> moderates = const [],
    this.channels = const {},
    this.people = const {},
    this.live = const [],
  }) : _next = http.dio.httpClientAdapter,
       moderates = [...moderates],
       _guestTokens = [...guestTokens],
       _blockedPages = [
         for (final page in blockedPages) [...page],
       ] {
    _accounts.addAll({
      for (final MapEntry(:key, :value) in accounts.entries) key: value as Json,
    });
    http.dio.httpClientAdapter = this;
  }

  final HttpClientAdapter _next;
  final _accounts = <String, Json>{};
  final List<String> _guestTokens;

  /// The signed-in person's block list, one entry per page.
  final List<List<Json>> _blockedPages;

  /// Channels the signed-in person moderates.
  final List<String> moderates;

  /// Everyone else on Twitch: the shown name of each login. While this is empty,
  /// `http.mock` answers for them.
  final Map<String, dynamic> channels;

  /// The same people by id, like `{"3002": {"name": "コケ", "login": "moss"}}`.
  final Map<String, dynamic> people;

  /// Names of the channels that are live. While this is empty, `http.mock`
  /// answers for them.
  final List<dynamic> live;

  /// While true nothing gets through, like in a tunnel.
  bool offline = false;

  /// While true every request gets the network's own page, like in a hotel
  /// before someone signs in to its wifi.
  bool behindPortal = false;

  /// Addresses that answer with an error, like `{'/users': 500}`.
  final failing = <String, int>{};

  /// Addresses that take a while to answer, like `{'/users/blocks': 2}` for two
  /// seconds. `GET /users/blocks` slows only the reading.
  final slow = <String, num>{};

  /// What the app asked, like `GET /validate as FAKE-WILLOW`.
  final asked = <String>[];

  /// Someone on a block list, as Twitch sends them.
  static Json blocked({
    required String id,
    required String name,
    String? login,
  }) => {
    'user_id': id,
    'user_login': login ?? name.toLowerCase(),
    'display_name': name,
  };

  void revoke(String token) => _accounts.remove(token);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final uri = options.uri;
    final path = switch ('${uri.host}${uri.path}') {
      final p when p.startsWith('id.twitch.tv/oauth2') => p.substring(19),
      final p when p.startsWith('api.twitch.tv/helix') => p.substring(19),
      _ => null,
    };
    if (offline) {
      if (path != null) {
        asked.add('${options.method} $path offline');
      }
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    }
    if (behindPortal) {
      return ResponseBody.fromString(
        '<html>Welcome to our wifi</html>',
        200,
        headers: {
          Headers.contentTypeHeader: ['text/html'],
        },
      );
    }
    final token = '${options.headers['Authorization']}'.replaceFirst(
      'Bearer ',
      '',
    );
    final answer = path == null
        ? null
        : _answer(options.method, path, uri, token);
    if (answer == null) {
      return _next.fetch(options, requestStream, cancelFuture);
    }

    final target = uri.queryParameters['target_user_id'];
    asked.add(
      path == '/token'
          ? 'POST /token'
          : '${options.method} $path'
                '${target == null ? '' : '?target_user_id=$target'} as $token',
    );
    final (status, body) = switch (failing[path]) {
      final failure? => (failure, _error(failure)),
      null => answer,
    };
    if (slow['${options.method} $path'] ?? slow[path] case final seconds?) {
      await Future<void>.delayed(
        Duration(milliseconds: (seconds * 1000).round()),
      );
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  static Json _error(int status) => {'status': status, 'message': 'FAKE-ERROR'};

  (int, Object?)? _answer(String method, String path, Uri uri, String token) {
    final account = _accounts[token];
    final isPerson = account?['id'] != null;
    switch ('$method $path') {
      case 'POST /token':
        final fresh = _guestTokens.removeAt(0);
        _accounts[fresh] = {};
        return (200, {'access_token': fresh, 'token_type': 'bearer'});
      case 'GET /validate':
        if (account == null) return (401, _error(401));
        return (
          200,
          {
            'client_id': 'FAKE-CLIENT',
            'scopes': account['permissions'],
            if (isPerson) 'user_id': account['id'],
          },
        );
      case 'GET /users' when uri.query.isEmpty:
        if (account == null) return (401, _error(401));
        if (!isPerson) return (400, _error(400));
        return (
          200,
          reply([
            userJson(
              id: account['id'] as String,
              name: account['name'] as String,
            ),
          ]),
        );
      case 'GET /users' when people[uri.queryParameters['id']] != null:
        final id = uri.queryParameters['id']!;
        final person = people[id] as Json;
        return (
          200,
          reply([
            userJson(
              id: id,
              name: person['name'] as String,
              login: person['login'] as String,
            ),
          ]),
        );
      case 'GET /users' when channels.isNotEmpty:
        if (account == null) return (401, _error(401));
        final login = uri.queryParameters['login'];
        return (
          200,
          reply([
            if (channels[login] case final String name)
              userJson(id: 'id-of-$login', name: name, login: login),
          ]),
        );
      case 'GET /streams' when live.isNotEmpty:
        if (account == null) return (401, _error(401));
        return (
          200,
          reply([for (final name in live) streamJson(name: name as String)]),
        );
      case 'GET /users/blocks':
        if (!isPerson) return (401, _error(401));
        final page = int.parse(uri.queryParameters['after'] ?? '0');
        if (page >= _blockedPages.length) return (200, reply([]));
        return (
          200,
          reply(
            // As it is now, however long the answer takes.
            [..._blockedPages[page]],
            cursor: page + 1 < _blockedPages.length ? '${page + 1}' : null,
          ),
        );
      case 'PUT /users/blocks':
        if (!isPerson) return (401, _error(401));
        final id = uri.queryParameters['target_user_id']!;
        if (people[id] case final Json person when failing[path] == null) {
          if (_blockedPages.isEmpty) _blockedPages.add([]);
          _blockedPages.first.add(
            blocked(
              id: id,
              name: person['name'] as String,
              login: person['login'] as String,
            ),
          );
        }
        return (204, null);
      case 'DELETE /users/blocks':
        if (!isPerson) return (401, _error(401));
        if (failing[path] == null) {
          for (final page in _blockedPages) {
            page.removeWhere(
              (user) =>
                  user['user_id'] == uri.queryParameters['target_user_id'],
            );
          }
        }
        return (204, null);
      case 'GET /moderation/channels':
        if (!isPerson) return (401, _error(401));
        return (
          200,
          reply([
            for (final id in moderates) {'broadcaster_id': id},
          ]),
        );
    }
    return null;
  }

  @override
  void close({bool force = false}) => _next.close(force: force);
}

/// Plays the shared cases in `test/cases/api/` against the app's real API
/// classes, client and sign-in, with made-up servers and a clock that jumps.
///
/// The servers answer in the order the requests arrive, whatever was asked, so
/// a case compares every request instead of only seeing that one matched. That
/// is why this doesn't use the answers by URL in `fake_http.dart`.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/apis/bttv_api.dart';
import 'package:frosty/apis/dio_client.dart';
import 'package:frosty/apis/ffz_api.dart';
import 'package:frosty/apis/seventv_api.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/apis/twitch_auth_interceptor.dart';
import 'package:frosty/apis/twitch_gql_api.dart';
import 'package:frosty/apis/unauthorized_interceptor.dart';
import 'package:frosty/constants.dart';
import 'package:frosty/models/badges.dart';
import 'package:frosty/models/category.dart';
import 'package:frosty/models/channel.dart';
import 'package:frosty/models/emotes.dart';
import 'package:frosty/models/followed_channel.dart';
import 'package:frosty/models/playback_access_token.dart';
import 'package:frosty/models/shared_chat_session.dart';
import 'package:frosty/models/stream.dart';
import 'package:frosty/models/user.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';

import '../support/cases.dart';
import '../support/fake_async.dart';
import '../support/fake_phone.dart';
import '../support/records.dart';

/// The Twitch token of whoever is signed in.
const appToken = 'FAKE-APP-TOKEN';

/// The Twitch token the app uses while nobody is signed in.
const anonymousToken = 'FAKE-ANONYMOUS-TOKEN';

/// The session cookie left by signing in on Twitch's own page.
const webCookie = 'FAKE-WEB-COOKIE';

class Apis {
  Apis(Dio dio)
    : twitch = TwitchApi(dio),
      gql = TwitchGqlApi(dio),
      bttv = BTTVApi(dio),
      ffz = FFZApi(dio),
      sevenTV = SevenTVApi(dio);

  final TwitchApi twitch;
  final TwitchGqlApi gql;
  final BTTVApi bttv;
  final FFZApi ffz;
  final SevenTVApi sevenTV;
}

/// Everything the app can ask a server, by the name the cases use.
final calls = <String, Future<Object?> Function(Apis on, Json a)>{
  // Streams and categories
  'top streams': (on, a) => on.twitch.getTopStreams(cursor: a['cursor']),
  'followed streams': (on, a) =>
      on.twitch.getFollowedStreams(id: a['userId'], cursor: a['cursor']),
  'followed channels': (on, a) =>
      on.twitch.getFollowedChannels(userId: a['userId'], cursor: a['cursor']),
  'streams in a category': (on, a) => on.twitch.getStreamsUnderCategory(
    gameId: a['categoryId'],
    cursor: a['cursor'],
  ),
  'stream of a channel': (on, a) => on.twitch.getStream(userLogin: a['login']),
  'streams of some channels': (on, a) =>
      on.twitch.getStreamsByIds(userIds: [...a['userIds'] as List]),
  'top categories': (on, a) => on.twitch.getTopCategories(cursor: a['cursor']),
  'category': (on, a) => on.twitch.getCategory(gameId: a['categoryId']),
  'search categories': (on, a) =>
      on.twitch.searchCategories(query: a['text'], cursor: a['cursor']),
  'search channels': (on, a) => on.twitch.searchChannels(query: a['text']),
  // People
  'signed-in user': (on, a) => on.twitch.getUserInfo(),
  'user': (on, a) => on.twitch.getUser(userLogin: a['login'], id: a['userId']),
  'users': (on, a) => on.twitch.getUsers(userLogins: [...a['logins'] as List]),
  'channel': (on, a) => on.twitch.getChannel(userId: a['userId']),
  'subscriber count': (on, a) =>
      on.twitch.getSubscriberCount(userId: a['userId']),
  'blocked users': (on, a) => on.twitch.getUserBlockedList(id: a['userId']),
  'block a user': (on, a) => on.twitch.blockUser(userId: a['userId']),
  'unblock a user': (on, a) => on.twitch.unblockUser(userId: a['userId']),
  // Signing in
  'anonymous token': (on, a) => on.twitch.getDefaultToken(),
  'check a token': (on, a) => on.twitch.validateToken(token: a['token']),
  // Chat
  'global emotes': (on, a) => on.twitch.getEmotesGlobal(),
  'channel emotes': (on, a) => on.twitch.getEmotesChannel(id: a['userId']),
  'emote set': (on, a) => on.twitch
      .getEmotesSets(setIds: [a['setId']])
      .then((sets) => sets[a['setId']] ?? const <Emote>[]),
  'my emotes': (on, a) => on.twitch.getUserEmotes(userId: a['userId']),
  'my follower emotes': (on, a) => on.twitch.getFollowerEmotes(
    userId: a['userId'],
    channelId: a['channelId'],
  ),
  'global badges': (on, a) => on.twitch.getBadgesGlobal(),
  'channel badges': (on, a) => on.twitch.getBadgesChannel(id: a['userId']),
  'shared chat': (on, a) =>
      on.twitch.getSharedChatSession(broadcasterId: a['userId']),
  'recent messages': (on, a) =>
      on.twitch.getRecentMessages(userLogin: a['login']),
  'name color': (on, a) => on.twitch.getUserChatColor(userId: a['userId']),
  'change name color': (on, a) =>
      on.twitch.updateUserChatColor(userId: a['userId'], color: a['color']),
  // Moderating
  'moderated channels': (on, a) =>
      on.twitch.getModeratedChannels(id: a['userId']),
  'delete a message': (on, a) => on.twitch.deleteChatMessage(
    broadcasterId: a['channelId'],
    moderatorId: a['moderatorId'],
    messageId: a['messageId'],
  ),
  'ban a user': (on, a) => on.twitch.banUser(
    broadcasterId: a['channelId'],
    moderatorId: a['moderatorId'],
    userIdToBan: a['userId'],
    duration: a['seconds'],
    reason: a['reason'],
  ),
  'unban a user': (on, a) => on.twitch.unbanUser(
    broadcasterId: a['channelId'],
    moderatorId: a['moderatorId'],
    userId: a['userId'],
  ),
  // Emote services
  'BetterTTV global emotes': (on, a) => on.bttv.getEmotesGlobal(),
  'BetterTTV channel emotes': (on, a) =>
      on.bttv.getEmotesChannel(id: a['userId']),
  'BetterTTV badges': (on, a) => on.bttv.getBadges(),
  'FrankerFaceZ global emotes': (on, a) => on.ffz.getEmotesGlobal(),
  'FrankerFaceZ channel': (on, a) => on.ffz.getRoomInfo(id: a['userId']),
  'FrankerFaceZ badges': (on, a) => on.ffz.getBadges(),
  '7TV global emotes': (on, a) => on.sevenTV.getEmotesGlobal(),
  '7TV channel emotes': (on, a) => on.sevenTV.getEmotesChannel(id: a['userId']),
  // Playback
  'playback token': (on, a) => on.gql.getPlaybackAccessToken(
    login: a['login'],
    authToken: a['webCookie'],
  ),
};

/// What came of one call.
class Outcome {
  Outcome._(this._sent, this._result, this._error, this._firebase);

  final List<SentRequest> _sent;
  final Object? _result;
  final Object? _error;
  final FakeFirebase _firebase;

  /// Every request the call sent, in order.
  List<RequestOptions> get sent => [for (final each in _sent) each.options];

  List<Json> get requests => [for (final each in _sent) each.toJson()];

  /// `result` or `error`, whichever it was.
  Json get ending => _error == null
      ? {'result': describe(_result)}
      : {'error': describeError(_error)};

  /// What was sent to the crash reports.
  List<Json> get crashReports => [
    for (final report in _firebase.errors)
      {
        'error': report.error.replaceFirst('ApiException: ', ''),
        'request': report.reason,
      },
  ];
}

/// Runs the cases in `test/cases/[path].json`, where `given` is a call and what
/// the servers answer, and `then` is what was asked and what came of it.
void runApiCases(String path) => runCases(path, (c) async {
  final outcome = await play(c.given as Json);
  final then = fillIn(c.then) as Json;

  expect(outcome.requests, then['requests'], reason: 'The requests');
  expect(outcome.ending, {
    for (final key in ['result', 'error'])
      if (then.containsKey(key)) key: then[key],
  });
  expect(
    outcome.crashReports,
    then['crashReports'] ?? isEmpty,
    reason: 'The crash reports',
  );
});

/// Signs in as `given.session` says, then makes `given.call`. [beforeCall] runs
/// in between.
Future<Outcome> play(Json given, {void Function()? beforeCall}) async {
  final name = given['call'] as String;
  final call = calls[name] ?? (throw ArgumentError('No call named "$name"'));
  final session = given['session'] as String? ?? 'signed in';
  fakeSecureStorage(switch (session) {
    'signed in' => {'user_token': appToken, 'gql_token': webCookie},
    'signed out' => {'default_token': anonymousToken},
    'never opened before' => {},
    _ => throw ArgumentError('No session named "$session"'),
  });
  final firebase = await fakeFirebase();

  final log = debugPrint;
  debugPrint = (message, {wrapWidth}) => printOnFailure('$message');
  try {
    return fakeAsync<Outcome>((time) {
      final servers = ScriptedServers(time);
      final dio = DioClient.createClient()..httpClientAdapter = servers;
      final apis = Apis(dio);
      final auth = AuthStore(twitchApi: apis.twitch);
      dio.interceptors
        ..add(TwitchAuthInterceptor(auth))
        ..add(UnauthorizedInterceptor(auth));

      if (session != 'never opened before') {
        auth.init();
        time.elapse(const Duration(seconds: 1));
        expect(auth.isLoggedIn, session == 'signed in');
      }

      final answers = given['servers'] as List? ?? const [];
      servers.startScript([for (final each in answers) each as Json]);
      beforeCall?.call();
      Object? result;
      Object? error;
      var done = false;
      call(apis, given['with'] as Json? ?? const {}).then(
        (value) {
          result = value;
          done = true;
        },
        onError: (Object e) {
          error = e;
          done = true;
        },
      );
      time.elapse(const Duration(minutes: 5));

      if (!done) fail('The call never finished');
      servers.checkFinished();
      for (final each in servers.sent) {
        each.checkSecretsStayHome();
      }
      return Outcome._(servers.sent, result, error, firebase);
    });
  } finally {
    debugPrint = log;
  }
}

/// Answers the requests of one call in order. Until [startScript] it answers
/// what signing in asks for.
class ScriptedServers implements HttpClientAdapter {
  ScriptedServers(this._time);

  final FakeAsync _time;
  List<Json>? _answers;
  var _started = Duration.zero;
  var _wasRefused = false;
  final sent = <SentRequest>[];

  void startScript(List<Json> answers) {
    _answers = [...answers];
    _started = _time.elapsed;
  }

  void checkFinished() =>
      expect(_answers, isEmpty, reason: 'Answers nobody asked for');

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final answers = _answers;
    if (answers == null) return _answer(options, _whileSigningIn(options));

    // After a refusal the app asks whether its token still works. That isn't
    // part of the call.
    if (answers.isEmpty &&
        _wasRefused &&
        options.uri.path == '/oauth2/validate') {
      return _answer(options, _whileSigningIn(options));
    }

    final at = _time.elapsed - _started;
    final body = [
      if (requestStream != null)
        await for (final part in requestStream) ...part,
    ];
    sent.add(SentRequest(options, utf8.decode(body), at));
    if (answers.isEmpty) throw StateError('One request too many');
    final answer = answers.removeAt(0);
    _wasRefused = answer['status'] == 401;
    return _answer(options, answer);
  }

  static Json _whileSigningIn(RequestOptions options) => {
    'status': 200,
    'body': switch (options.uri.path) {
      '/oauth2/validate' => {'user_id': '9001', 'scopes': <String>[]},
      '/helix/users' => reply([userJson(id: '9001', name: 'Willow')]),
      _ => reply([]),
    },
  };

  static ResponseBody _answer(RequestOptions request, Json answer) {
    if (answer['fails'] case final String how) throw _failures[how]!(request);
    final text = answer['text'] as String?;
    return ResponseBody.fromBytes(
      utf8.encode(
        text ?? (answer.containsKey('body') ? jsonEncode(answer['body']) : ''),
      ),
      answer['status'] as int,
      headers: {
        Headers.contentTypeHeader: [
          answer['type'] as String? ?? 'application/json',
        ],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// How a request can fail before there is a reply.
final _failures = <String, DioException Function(RequestOptions request)>{
  'no network': (request) => DioException.connectionError(
    requestOptions: request,
    reason: 'FAKE-NO-NETWORK',
  ),
  'connecting takes too long': (request) => DioException.connectionTimeout(
    timeout: request.connectTimeout!,
    requestOptions: request,
  ),
  'sending takes too long': (request) => DioException.sendTimeout(
    timeout: request.sendTimeout!,
    requestOptions: request,
  ),
  'the reply takes too long': (request) => DioException.receiveTimeout(
    timeout: request.receiveTimeout!,
    requestOptions: request,
  ),
  'the server is not who it says': (request) =>
      DioException.badCertificate(requestOptions: request),
};

class SentRequest {
  SentRequest(this.options, this.body, this.at);

  final RequestOptions options;
  final String body;

  /// How long after the call began it was sent.
  final Duration at;

  /// What every request carries, checked once by `every_request.json`. Cases
  /// only name the headers that differ.
  static const _usual = {
    'user-agent': 'Frosty (Flutter Twitch Client)',
    'accept': 'application/json',
    'content-type': 'application/json',
    'connection': 'keep-alive',
    'content-length': null,
  };

  Json toJson() {
    final uri = options.uri;
    final headers = {
      for (final MapEntry(:key, :value) in options.headers.entries)
        if (!_usual.containsKey(key.toLowerCase()) ||
            _usual[key.toLowerCase()] != null &&
                _usual[key.toLowerCase()] != value)
          key.toLowerCase(): value,
    };
    return {
      'method': options.method,
      'url': '$uri'.split('?').first,
      if (uri.queryParametersAll.isNotEmpty)
        'query': {
          for (final MapEntry(:key, :value) in uri.queryParametersAll.entries)
            key: value.length == 1 ? value.single : value,
        },
      if (headers.isNotEmpty) 'headers': headers,
      if (body.isNotEmpty) 'body': jsonDecode(body),
      if (at > Duration.zero) 'at': at.inMilliseconds / 1000,
    };
  }

  /// The app's token is only for Twitch's official API, and the web cookie only
  /// for the API behind Twitch's own site.
  void checkSecretsStayHome() {
    final url = '${options.uri}';
    final everything = '$url ${options.headers} $body';
    if (everything.contains(appToken) || everything.contains(anonymousToken)) {
      expect(
        url,
        anyOf(
          startsWith('https://api.twitch.tv/helix/'),
          startsWith('https://id.twitch.tv/oauth2/'),
        ),
        reason: "The app's token went to the wrong server",
      );
    }
    if (everything.contains(webCookie)) {
      expect(
        url,
        'https://gql.twitch.tv/gql',
        reason: 'The web cookie went to the wrong server',
      );
    }
  }
}

/// Puts the client id and secret the tests were built with where a case says
/// `{client id}` and `{client secret}`. Both are empty unless passed with
/// `--dart-define`.
Object? fillIn(Object? json) => switch (json) {
  final String text =>
    text
        .replaceAll('{client id}', clientId)
        .replaceAll('{client secret}', secret),
  final List<dynamic> list => [for (final each in list) fillIn(each)],
  final Map<String, dynamic> map => {
    for (final MapEntry(:key, :value) in map.entries) key: fillIn(value),
  },
  _ => json,
};

/// Says what went wrong the way a case does. Anything that isn't one of the
/// app's own API errors is an `unreadable reply`, which callers that only
/// expect API errors don't catch.
Json describeError(Object? error) => switch (error) {
  final ApiException e => {
    'kind': switch (e) {
      NetworkException() => 'no network',
      TimeoutException() => 'timeout',
      NotFoundException() => 'not found',
      UnauthorizedException() => 'signed out',
      ServerException() => 'server error',
      _ => 'other',
    },
    'message': e.message,
    'status': ?e.statusCode,
  },
  TestFailure() => throw error,
  _ => {'kind': 'unreadable reply'},
};

/// Turns what a call returned into plain JSON.
Object? describe(Object? value) => switch (value) {
  null || bool() || num() || String() => value,
  final StreamsTwitch page => {
    'streams': describe(page.data),
    'next': ?page.pagination['cursor'],
  },
  final StreamTwitch s => {
    'userId': s.userId,
    'login': s.userLogin,
    'name': s.userName,
    'categoryId': s.gameId,
    'category': s.gameName,
    'title': s.title,
    'viewers': s.viewerCount,
    'startedAt': s.startedAt,
    'thumbnail': s.thumbnailUrl,
  },
  final FollowedChannels page => {
    'channels': [
      for (final channel in page.data)
        {
          'userId': channel.broadcasterId,
          'login': channel.broadcasterLogin,
          'name': channel.broadcasterName,
          'followedAt': channel.followedAt!.toUtc().toIso8601String(),
        },
    ],
    'total': page.total,
    'next': ?page.pagination['cursor'],
  },
  final CategoriesTwitch page => {
    'categories': [
      for (final category in page.data)
        {
          'id': category.id,
          'name': category.name,
          'boxArt': category.boxArtUrl,
        },
    ],
    'next': ?page.pagination?['cursor'],
  },
  final ChannelQuery c => {
    'userId': c.id,
    'login': c.broadcasterLogin,
    'name': c.displayName,
    'live': c.isLive,
    'startedAt': c.startedAt,
  },
  final Channel c => {
    'userId': c.broadcasterId,
    'login': c.broadcasterLogin,
    'name': c.broadcasterName,
    'language': c.broadcasterLanguage,
    'title': c.title,
    'categoryId': c.gameId,
    'category': c.gameName,
  },
  final UserTwitch u => {
    'userId': u.id,
    'login': u.login,
    'name': u.displayName,
    'picture': u.profileImageUrl,
  },
  final UserBlockedTwitch u => {
    'userId': u.userId,
    'login': u.userLogin,
    'name': u.displayName,
  },
  final TwitchTokenInfo t => {'scopes': t.scopes, 'userId': ?t.userId},
  final SharedChatSession s => {
    'id': s.sessionId,
    'hostId': s.hostBroadcasterId,
    'channelIds': [for (final each in s.participants) each.broadcasterId],
    'createdAt': s.createdAt,
    'updatedAt': s.updatedAt,
  },
  final Emote e => {
    'name': e.name,
    'originalName': ?e.realName,
    'type': '${e.type}',
    'url': e.url,
    'width': ?e.width,
    'height': ?e.height,
    if (e.zeroWidth) 'overlaid': true,
    'ownerId': ?e.ownerId,
    'ownerName': ?e.ownerDisplayName,
    'ownerLogin': ?e.ownerUsername,
  },
  final ChatBadge b => {
    'name': b.name,
    'type': '${b.type}',
    'url': b.url,
    'color': ?b.color,
  },
  (final RoomFFZ room, final List<Emote> emotes) => {
    'vipBadge': ?_images(room.vipBadge),
    'moderatorBadge': ?_images(room.modUrls),
    'emotes': describe(emotes),
  },
  (final String? setId, final List<Emote> emotes) => {
    'setId': ?setId,
    'emotes': describe(emotes),
  },
  final PlaybackAccessToken t => {
    'token': t.value,
    'signature': t.signature,
    'hidesAds': t.hideAds,
    'restrictedQualities': t.restrictedQualities,
  },
  final List<dynamic> list => [for (final each in list) describe(each)],
  final Map<String, dynamic> map => {
    for (final MapEntry(:key, :value) in map.entries) key: describe(value),
  },
  _ => throw ArgumentError('No description for ${value.runtimeType}'),
};

Json? _images(ImagesFFZ? images) => images == null
    ? null
    : {'small': images.url1x, 'medium': ?images.url2x, 'large': ?images.url4x};

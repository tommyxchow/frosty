import 'dart:async';

import 'package:collection/collection.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/apis/twitch_api.dart';

/// Finds out where people's profile pictures are, and remembers it until the
/// app closes.
///
/// A stream doesn't come with its streamer's picture. Asking for each person
/// alone uses up what Twitch allows per minute when someone scrolls quickly, so
/// everyone who is asked for at the same moment goes into one request.
abstract final class ProfilePictures {
  /// The most people Twitch looks up in one request.
  static const _maxPerRequest = 100;

  static final _urls = <String, String>{};
  static final _pending = <String, Completer<String>>{};

  /// Who goes into the next request.
  static var _waiting = <String>[];

  /// The address of the picture of [login], if it is known by now.
  static String? known(String login) => _urls[login];

  static Future<String> urlOf(String login, TwitchApi twitchApi) {
    if (_urls[login] case final url?) return Future.value(url);
    if (_pending[login] case final pending?) return pending.future;

    if (_waiting.isEmpty) scheduleMicrotask(() => _ask(twitchApi));
    _waiting.add(login);
    return (_pending[login] = Completer()).future;
  }

  /// Looks up everyone on a page of a list before its rows ask.
  static void load(Iterable<String> logins, TwitchApi twitchApi) {
    for (final login in logins) {
      urlOf(login, twitchApi).ignore();
    }
  }

  static void _ask(TwitchApi twitchApi) {
    final logins = _waiting;
    _waiting = [];
    for (final some in logins.slices(_maxPerRequest)) {
      _askFor(some, twitchApi);
    }
  }

  static Future<void> _askFor(List<String> logins, TwitchApi twitchApi) async {
    try {
      final users = await twitchApi.getUsers(userLogins: logins);
      for (final user in users) {
        _urls[user.login] = user.profileImageUrl;
      }
    } catch (error, stackTrace) {
      for (final login in logins) {
        _pending.remove(login)!.completeError(error, stackTrace);
      }
      return;
    }

    for (final login in logins) {
      final asked = _pending.remove(login)!;
      final url = _urls[login];
      if (url != null) {
        asked.complete(url);
      } else {
        asked.completeError(const NotFoundException('User does not exist'));
      }
    }
  }
}

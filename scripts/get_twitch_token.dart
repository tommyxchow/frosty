// Gets a Twitch token for signing in to Frosty while testing.
//
// Usage: dart run scripts/get_twitch_token.dart
//
// Opens Twitch in your browser. After you authorize, paste the address you land
// on back here, and the token goes on your clipboard. Then long-press the
// Anonymous account in Frosty's settings to sign in with it.
//
// Reads CLIENT_ID from the environment or .env, or asks for it. It never prints
// the token.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:frosty/utils/twitch_oauth_scopes.dart';

const redirectUri = 'https://twitch.tv/login';

Future<void> main() async {
  final clientId = _resolve('CLIENT_ID', _loadEnvFile());
  if (clientId == null || clientId.isEmpty) {
    _fail('CLIENT_ID is required. Add it to .env or export it in your shell.');
  }

  final url = authorizeUrl(clientId);
  stdout.writeln('Opening Twitch in your browser. If nothing opens, go to:');
  stdout.writeln('$url\n');
  final (command, arguments) = openCommand(Platform.operatingSystem, '$url');
  try {
    await Process.run(command, arguments);
  } on ProcessException {
    // The link is printed above.
  }

  final token = await _askForToken();
  final info = await _validate(token, clientId);
  await _copy(token);

  stdout.writeln('Signed in as ${info.login}, until ${_day(info.expires)}.');
  stdout.writeln(
    'The token is on your clipboard. In Frosty, open Settings and long-press '
    'the Anonymous account to sign in with it.',
  );
}

Uri authorizeUrl(String clientId) =>
    Uri.https('id.twitch.tv', '/oauth2/authorize', {
      'client_id': clientId,
      'redirect_uri': redirectUri,
      'response_type': 'token',
      // Core scopes only, like the app's own login. Use the in-app "Enable
      // moderator tools" flow when moderator scopes are needed.
      'scope': twitchUserScopeQuery,
      // Always shows whose account this is, and lets you switch.
      'force_verify': 'true',
    });

/// The command that opens [url] in the default browser.
///
/// On Windows this can't go through `cmd /c start`, which cuts the address off
/// at its first `&`.
(String, List<String>) openCommand(String os, String url) => switch (os) {
  'windows' => ('rundll32', ['url.dll,FileProtocolHandler', url]),
  'macos' => ('open', [url]),
  _ => ('xdg-open', [url]),
};

/// The token in the address Twitch returns to, or null if there is none.
///
/// Takes only letters and digits, since anything else in the token would come
/// back in Dart's error message, and be printed.
String? tokenFromAddress(String address) =>
    RegExp('[#&]access_token=([A-Za-z0-9]+)').firstMatch(address)?.group(1);

Future<String> _askForToken() async {
  stdout.writeln(
    '\nAfter you press Authorize, copy the whole address of the page you land '
    'on. It starts with https://www.twitch.tv/login#access_token=. If Twitch '
    'has already moved on to its home page, press Back.\n',
  );

  // Hidden, so the token doesn't stay on the screen.
  final hide = stdin.hasTerminal;
  stdout.write(
    'Paste it here and press Enter${hide ? ' (it stays hidden)' : ''}: ',
  );
  // Ctrl+C would end the script with typing still hidden in the terminal. This
  // needs the read below to be async, since a sync one blocks the signal.
  final interrupt = ProcessSignal.sigint.watch().listen((_) {
    if (hide) stdin.echoMode = true;
    exit(130);
  });
  if (hide) stdin.echoMode = false;
  // latin1 takes any byte, so a paste that's cut off can't throw.
  final lines = StreamIterator(
    stdin.transform(latin1.decoder).transform(const LineSplitter()),
  );
  final address = await lines.moveNext() ? lines.current : '';
  // Before the cancel, which closes stdin.
  if (hide) stdin.echoMode = true;
  await lines.cancel();
  await interrupt.cancel();
  stdout.writeln();

  final token = tokenFromAddress(address);
  if (token == null) {
    _fail('That address has no #access_token= part. Run this again to retry.');
  }
  return token;
}

/// Asks Twitch whose token this is and how long it lasts.
Future<({String login, DateTime expires})> _validate(
  String token,
  String clientId,
) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      Uri.https('id.twitch.tv', '/oauth2/validate'),
    );
    request.headers.set(HttpHeaders.authorizationHeader, 'OAuth $token');
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode == HttpStatus.unauthorized) {
      _fail('Twitch says this token is not valid. Run this again to retry.');
    }
    if (response.statusCode != HttpStatus.ok) {
      _fail('Twitch answered ${response.statusCode}. Try again in a minute.');
    }
    return parseTokenInfo(body, clientId: clientId, now: DateTime.now());
  } on FormatException catch (e) {
    _fail(e.message);
  } on IOException {
    _fail('Twitch could not be reached. Check your connection and try again.');
  } finally {
    client.close();
  }
}

/// Reads Twitch's answer about a user token, or throws a [FormatException].
({String login, DateTime expires}) parseTokenInfo(
  String body, {
  required String clientId,
  required DateTime now,
}) {
  switch (jsonDecode(body)) {
    case {
      'client_id': final String tokenClientId,
      'login': final String login,
      'expires_in': final int seconds,
    }:
      if (tokenClientId != clientId) {
        throw const FormatException(
          'This token belongs to another app, so Frosty cannot use it.',
        );
      }
      return (login: login, expires: now.add(Duration(seconds: seconds)));
    default:
      throw const FormatException('This is not a token for a Twitch account.');
  }
}

String _day(DateTime date) =>
    '${date.year}-${'${date.month}'.padLeft(2, '0')}-'
    '${'${date.day}'.padLeft(2, '0')}';

Future<void> _copy(String text) async {
  final commands = switch (Platform.operatingSystem) {
    'windows' => [
      ['clip'],
    ],
    'macos' => [
      ['pbcopy'],
    ],
    // X11, then Wayland.
    _ => [
      ['xclip', '-selection', 'clipboard'],
      ['wl-copy'],
    ],
  };
  for (final [command, ...arguments] in commands) {
    try {
      final process = await Process.start(command, arguments);
      process.stdin.write(text);
      await process.stdin.close();
      if (await process.exitCode == 0) return;
    } on IOException {
      // Not installed, or it stopped early. Try the next one.
    }
  }
  _fail(
    'The token could not be put on the clipboard. This needs '
    '${commands.map((command) => command.first).join(' or ')}.',
  );
}

/// Reads a value from the environment, then .env, then asks for it.
String? _resolve(String name, Map<String, String> envFile) {
  final fromEnv = Platform.environment[name];
  if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;

  final fromFile = envFile[name];
  if (fromFile != null && fromFile.isNotEmpty) return fromFile;

  stdout.write('$name: ');
  return stdin.readLineSync()?.trim();
}

/// Parses the .env file next to this script's project root.
Map<String, String> _loadEnvFile() {
  final scriptDir = File(Platform.script.toFilePath()).parent;
  final projectDir = scriptDir.parent;
  final envFile = File('${projectDir.path}/.env');

  if (!envFile.existsSync()) return {};

  final result = <String, String>{};
  for (final line in envFile.readAsLinesSync()) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final eq = trimmed.indexOf('=');
    if (eq < 0) continue;
    result[trimmed.substring(0, eq)] = trimmed.substring(eq + 1);
  }
  return result;
}

Never _fail(String message) {
  stderr.writeln('\n$message');
  exit(1);
}

import 'package:material_ui/material_ui.dart';

/// Twitch API client ID.
const clientId = String.fromEnvironment('CLIENT_ID');

/// Twitch GQL client ID (web player, used for playback access tokens).
const twitchGqlClientId = 'kimne78kx3ncx6brgo4mv6wki5h1ko';

/// SharedPreferences key for the per-channel last-selected stream quality.
/// A saved variant that doesn't exist on the target channel (e.g. 1080p on a
/// source-only channel) falls back to Auto via the quality-list lookup.
String lastStreamQualityKey(String userLogin) =>
    'last_stream_quality_$userLogin';

/// Legacy global key. Cleared on startup during SharedPreferences init.
const kLegacyLastStreamQualityKey = 'last_stream_quality';

/// Twitch API client secret.
const secret = String.fromEnvironment('SECRET');

/// BTTV emotes with zero width to allow for overlaying other emotes.
const zeroWidthEmotes = [
  'SoSnowy',
  'IceCold',
  'SantaHat',
  'TopHat',
  'ReinDeer',
  'CandyCane',
  'cvMask',
  'cvHazmat',
];

/// Regex for matching strings that contain lower or upper case English characters.
final regexEnglish = RegExp(r'[a-zA-Z]');

/// Regex for matching strings that contain only numeric characters.
final regexNumbersOnly = RegExp(r'^\d+$');

/// Regex for matching URLs in text. A file name like `tree.pdf` is not one, even
/// though `zip` is a real ending too, unless something says it's an address:
/// `https://`, `www.` or a path.
final regexLink = RegExp(
  r'(?<![A-Za-z0-9_.-])' // left boundary
  r'(?!(?<!//)(?!www\.)(?:[A-Za-z0-9_-]+\.)+' // ── not a file name ──
  r'(?:exe|png|jpe?g|gif|bmp|webp|mp4|avi|zip|rar|pdf)'
  r'(?![A-Za-z0-9/?#-]|\.[A-Za-z0-9]|:\d))'
  r'(?:www\.)?' // optional www.
  r'(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+'
  r'[A-Za-z]{2,63}' // TLD
  r'(?::\d{1,5})?' // optional :port
  r'(?:/[^\s]*)?' // optional path / query / hash
  r'(?![A-Za-z0-9-])', // right boundary
  caseSensitive: false,
);

/// Standard corner radius for card thumbnails and box art.
const kCardBorderRadius = BorderRadius.all(Radius.circular(8));

/// The default badge width and height.
const defaultBadgeSize = 18.0;

/// The default emote width and height when none are provided.
const defaultEmoteSize = 28.0;

/// Available named chat colors for Twitch users.
const chatColorNames = [
  'blue',
  'blue_violet',
  'cadet_blue',
  'chocolate',
  'coral',
  'dodger_blue',
  'firebrick',
  'golden_rod',
  'green',
  'hot_pink',
  'orange_red',
  'red',
  'sea_green',
  'spring_green',
  'yellow_green',
];

/// Color values for the named chat colors.
const Map<String, Color> chatColorValues = {
  'blue': Color(0xFF0000FF),
  'blue_violet': Color(0xFF8A2BE2),
  'cadet_blue': Color(0xFF5F9EA0),
  'chocolate': Color(0xFFD2691E),
  'coral': Color(0xFFFF7F50),
  'dodger_blue': Color(0xFF1E90FF),
  'firebrick': Color(0xFFB22222),
  'golden_rod': Color(0xFFDAA520),
  'green': Color(0xFF008000),
  'hot_pink': Color(0xFFFF69B4),
  'orange_red': Color(0xFFFF4500),
  'red': Color(0xFFFF0000),
  'sea_green': Color(0xFF2E8B57),
  'spring_green': Color(0xFF00FF7F),
  'yellow_green': Color(0xFF9ACD32),
};

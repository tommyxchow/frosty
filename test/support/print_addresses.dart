/// Prints every address the app was built with, for `addresses_test.dart`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:frosty/addresses.dart';

void main() => stdout.write(
  jsonEncode([
    twitchHelixUrl,
    twitchOAuthUrl,
    twitchGqlUrl,
    twitchChatUrl,
    twitchPlaylistUrl,
    twitchWebPlayerUrl,
    twitchLoginDoneUrl,
    twitchHomeAfterLoginUrl,
    twitchEmotePicturesUrl,
    twitchBadgePicturesUrl,
    recentMessagesUrl,
    bttvUrl,
    bttvEmotePicturesUrl,
    ffzUrl,
    sevenTVUrl,
    sevenTVEventsUrl,
    sevenTVEmotePagesUrl,
    bttvEmotePagesUrl,
    ffzEmotePagesUrl,
    twitchPagesUrl,
    sevenTVPictureScheme,
  ]),
);

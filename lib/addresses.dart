/// Where Frosty finds Twitch and the emote services.
///
/// A test build can ask a pretend Twitch instead, which
/// `--dart-define=TEST_SERVER=<host>:<port>` names. `docs/pretend-twitch.md` has
/// the rest. A store build doesn't look at that setting.
library;

/// The two kinds of build that people get. Flutter calls them release and
/// profile, and a debug build is neither.
const _isStoreBuild =
    bool.fromEnvironment('dart.vm.product') ||
    bool.fromEnvironment('dart.vm.profile');

const _testServer = _isStoreBuild ? '' : String.fromEnvironment('TEST_SERVER');

// The pretend Twitch is one address, so the real host comes first in the path.
const _https = _testServer == '' ? 'https://' : 'http://$_testServer/';
const _wss = _testServer == '' ? 'wss://' : 'ws://$_testServer/';

const twitchHelixUrl = '${_https}api.twitch.tv/helix';
const twitchOAuthUrl = '${_https}id.twitch.tv/oauth2';
const twitchGqlUrl = '${_https}gql.twitch.tv';
const twitchChatUrl = '${_wss}irc-ws.chat.twitch.tv:443';

/// The list of qualities of a live stream, under the name of its channel.
const twitchPlaylistUrl = '${_https}usher.ttvnw.net/api/v2/channel/hls';
const twitchWebPlayerUrl = '${_https}player.twitch.tv/';

/// Where Twitch sends somebody after the login page, with their sign-in.
const twitchLoginDoneUrl = '${_https}twitch.tv/login';

/// Where that page goes by itself, once the page is signed in too.
const twitchHomeAfterLoginUrl = '${_https}www.twitch.tv/?no-reload=true';

const twitchEmotePicturesUrl = '${_https}static-cdn.jtvnw.net/emoticons/v2';
const twitchBadgePicturesUrl = '${_https}static-cdn.jtvnw.net/badges/v1';

const recentMessagesUrl = '${_https}recent-messages.robotty.de/api/v2';

const bttvUrl = '${_https}api.betterttv.net/3/cached';
const bttvEmotePicturesUrl = '${_https}cdn.betterttv.net/emote';

const ffzUrl = '${_https}api.frankerfacez.com/v1';

const sevenTVUrl = '${_https}7tv.io/v3';
const sevenTVEventsUrl = '${_wss}events.7tv.io/v3';

/// Pages a person opens, each followed by an emote's id or a channel's login.
const sevenTVEmotePagesUrl = '${_https}7tv.app/emotes';
const bttvEmotePagesUrl = '${_https}betterttv.com/emotes';
const ffzEmotePagesUrl = '${_https}www.frankerfacez.com/emoticon';
const twitchPagesUrl = '${_https}www.twitch.tv';

/// 7TV gives the address of a picture without this part.
const sevenTVPictureScheme = _testServer == '' ? 'https:' : 'http:';

/// How many parts of a path are not the service's own: the real host, for a
/// test server.
const pathPartsBefore = _testServer == '' ? 0 : 1;

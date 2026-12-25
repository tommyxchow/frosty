/// The permissions every sign-in has had since before [TwitchFeature]. Without
/// one of these the app itself doesn't work, so a refused request says so.
///
/// Twitch only lets an app ask for what it uses today, and may suspend one that
/// asks for more: https://dev.twitch.tv/docs/authentication/scopes
const twitchUserScopes = <String>[
  'chat:read',
  'chat:edit',
  'user:read:follows',
  'user:read:blocked_users',
  'user:manage:blocked_users',
  'user:manage:chat_color',
];

/// A part of the app that needs permissions of its own.
///
/// People who signed in before it keep everything else. To add one:
/// 1. Give it a line here, once the app uses it.
/// 2. Ask `AuthStore.isAllowed` before the request that needs it.
/// 3. Show a `PermissionOffer` where people would look for it.
enum TwitchFeature {
  everyEmote(
    scopes: ['user:read:emotes'],
    isInEverySignIn: true,
    pageTitle: 'Log in again',
    goal: 'show all your emotes',
    place: 'the emote menu',
    failedTitle: 'Emotes not added',
    notGranted: 'Permission to view your emotes was not granted.',
  ),

  /// Only for people who turn it on, so nobody else is asked to let Frosty ban.
  moderatorTools(
    scopes: [
      'user:read:moderated_channels',
      'moderator:manage:chat_messages',
      'moderator:manage:banned_users',
    ],
    isInEverySignIn: false,
    pageTitle: 'Enable moderator tools',
    goal: 'enable moderator tools',
    place: 'a channel you moderate',
    failedTitle: 'Moderator tools not enabled',
    notGranted: 'Moderator permissions were not granted.',
  );

  const TwitchFeature({
    required this.scopes,
    required this.isInEverySignIn,
    required this.pageTitle,
    required this.goal,
    required this.place,
    required this.failedTitle,
    required this.notGranted,
  });

  final List<String> scopes;

  /// Whether a normal sign-in asks for [scopes] too.
  final bool isInEverySignIn;

  /// The title of the login page when it's for this.
  final String pageTitle;

  /// What allowing it does, to go after "to", and where to do that.
  final String goal;
  final String place;

  /// What it says when that didn't work.
  final String failedTitle;
  final String notGranted;
}

/// What the login page asks for: everything a normal sign-in needs, and what
/// [extra] needs.
List<String> twitchSignInScopes({Set<TwitchFeature> extra = const {}}) => [
  ...twitchUserScopes,
  for (final feature in TwitchFeature.values)
    if (feature.isInEverySignIn || extra.contains(feature)) ...feature.scopes,
];

/// Human-readable labels for Frosty-requested scopes.
const twitchScopeLabels = <String, String>{
  'chat:read': 'Read chat messages',
  'chat:edit': 'Send chat messages',
  'user:read:follows': 'View followed channels',
  'user:read:blocked_users': 'View blocked users',
  'user:manage:blocked_users': 'Block and unblock users',
  'user:manage:chat_color': 'Change chat name color',
  'user:read:emotes': 'View your emotes',
  'user:read:moderated_channels': 'View channels you moderate',
  'moderator:manage:chat_messages': 'Delete chat messages as a moderator',
  'moderator:manage:banned_users': 'Timeout and ban users as a moderator',
};

/// Scopes in [required] that are not present in [granted].
List<String> missingTwitchScopes({
  required Iterable<String> granted,
  Iterable<String> required = twitchUserScopes,
}) {
  final grantedSet = granted.toSet();
  return required.where((scope) => !grantedSet.contains(scope)).toList();
}

String _scopeBullets(Iterable<String> scopes) => scopes
    .map((scope) => '• ${twitchScopeLabels[scope] ?? scope}')
    .join('\n');

/// Dialog body for a Twitch Helix/OAuth 401 on a core (non-mod) request.
///
/// Missing-permissions copy only lists **core** scopes. A token that already
/// has core scopes is treated as expired/invalid rather than as missing the
/// permissions of a [TwitchFeature], so nobody is nagged about those.
String unauthorizedDialogMessage({
  required bool isLoggedIn,
  required Iterable<String> grantedScopes,
}) {
  if (!isLoggedIn) {
    return 'Your session has expired. Please log in again to continue.';
  }

  final missing = missingTwitchScopes(granted: grantedScopes);
  if (missing.isEmpty) {
    return 'Your session has expired. Please log in again to continue.';
  }

  return 'Frosty needs additional Twitch permissions:\n\n'
      '${_scopeBullets(missing)}\n\n'
      'Log in again to grant them.';
}

/// Copy for the explicit moderator-tools opt-in dialog.
String enableModeratorToolsDialogMessage() {
  return 'Enable moderator tools to manage chat in channels you moderate:\n\n'
      '${_scopeBullets(TwitchFeature.moderatorTools.scopes)}\n\n'
      'You will be asked to authorize these permissions with Twitch.';
}

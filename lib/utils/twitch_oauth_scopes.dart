/// Core OAuth scopes Frosty requests on a normal Twitch login.
///
/// Matches the pre-moderator-tools set so existing tokens remain valid without
/// a re-consent nag for non-moderators.
const twitchUserScopes = <String>[
  'chat:read',
  'chat:edit',
  'user:read:follows',
  'user:read:blocked_users',
  'user:manage:blocked_users',
  'user:manage:chat_color',
];

/// Moderator-only scopes requested via an explicit opt-in upgrade.
const twitchModeratorScopes = <String>[
  'user:read:moderated_channels',
  'moderator:manage:chat_messages',
  'moderator:manage:banned_users',
];

/// Core + moderator scopes for an opted-in moderator session.
const twitchAllUserScopes = <String>[
  ...twitchUserScopes,
  ...twitchModeratorScopes,
];

/// Space-separated scope string for Twitch's authorize URL (core only).
String get twitchUserScopeQuery => twitchUserScopes.join(' ');

/// Space-separated scope string for Twitch's authorize URL (core + mod).
String get twitchAllUserScopeQuery => twitchAllUserScopes.join(' ');

/// Human-readable labels for Frosty-requested scopes.
const twitchScopeLabels = <String, String>{
  'chat:read': 'Read chat messages',
  'chat:edit': 'Send chat messages',
  'user:read:follows': 'See the channels you follow',
  'user:read:blocked_users': 'View blocked users',
  'user:manage:blocked_users': 'Block and unblock users',
  'user:manage:chat_color': 'Change your username color',
  'user:read:moderated_channels': 'View channels you moderate',
  'moderator:manage:chat_messages': 'Delete chat messages as a moderator',
  'moderator:manage:banned_users': 'Time out and ban users as a moderator',
};

/// Whether [granted] includes every moderator scope Frosty needs.
bool hasModeratorScopes(Iterable<String> granted) =>
    missingTwitchScopes(
      granted: granted,
      required: twitchModeratorScopes,
    ).isEmpty;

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
/// has core scopes is treated as expired/invalid rather than "missing mod
/// permissions" so non-mods are never nagged about moderator consent.
String unauthorizedDialogMessage({
  required bool isLoggedIn,
  required Iterable<String> grantedScopes,
}) {
  final missing = missingTwitchScopes(granted: grantedScopes);
  if (!isLoggedIn || missing.isEmpty) {
    return 'Twitch does this now and then. '
        'Log in again to bring back the channels you follow and to chat.';
  }

  return 'Your Twitch login doesn\'t cover this yet:\n\n'
      '${_scopeBullets(missing)}\n\n'
      'Log in again to allow it.';
}

/// Copy for the explicit moderator-tools opt-in dialog.
String enableModeratorToolsDialogMessage() {
  return 'To moderate chat in Frosty, you need to allow this on Twitch:\n\n'
      '${_scopeBullets(twitchModeratorScopes)}\n\n'
      'Twitch asks you about it next.';
}

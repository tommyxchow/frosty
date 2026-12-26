// Where to tap when a walk can't look for a name.
var ios = maestro.platform === 'ios';
// The first row of emotes, in the emote menu and among the recent ones. An emote has
// no name.
output.emotes = ios ? '81%' : '76%';
output.recent = ios ? '75%' : '71%';
// The tabs above two chats, for a tap that has no time to look for one.
output.tabs = ios ? '35.6%' : '30.6%';

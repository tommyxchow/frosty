// Where the first row of emotes is, in the emote menu and among the recent ones. An
// emote has no name that a walk could look for.
var ios = maestro.platform === 'ios';
output.emotes = ios ? '81%' : '76%';
output.recent = ios ? '75%' : '71%';

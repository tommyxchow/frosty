// Checks that the chat messages the pretend Twitch got are LINES, one per line.
var heard = json(http.get('http://localhost:4000/pretend').body).heard;
var pattern = new RegExp('^(' + LINES.trim().split('\n').join(')\n(') + ')$');
if (!pattern.test(heard.join('\n'))) throw new Error('It heard: ' + JSON.stringify(heard));

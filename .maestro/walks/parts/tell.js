// Tells the pretend Twitch what to do. ORDER is one of those in
// pretend-twitch/server.ts, as JSON.
var answer = http.post('http://localhost:4000/pretend', { body: ORDER });
if (!answer.ok) throw new Error('The pretend Twitch refused ' + ORDER + ': ' + answer.body);

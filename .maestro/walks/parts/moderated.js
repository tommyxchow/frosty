// Checks that what a moderator did is ACTIONS, one per line.
var did = json(http.get('http://localhost:4001/pretend').body).moderation.join('\n');
if (did !== ACTIONS.trim()) throw new Error('It was told: ' + did);

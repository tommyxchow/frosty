# Playing the chat cases

Most files here are small scripts: `given` sets the scene, each step in `when` happens in order, and `then` is read right after the last step. The Dart player is `test/screens/channel/chat/chat_script.dart`. This says what a player in another language has to do.

The channel is `mapletree` ("MapleTree", id 2002). The person watching is `willow` ("Willow", id 9001) with the token `FAKE-TOKEN`, or signed out with the app's own token `FAKE-APP-TOKEN`.

## Where a case starts

The clock says 2015-01-01T00:00:00Z when chat opens, and only `after` moves it.

Chat has joined: the server said welcome, the emotes have loaded, and no time has passed since. Every line from before that is left out of `shown`: `Connecting to chat...`, the welcome, recent messages, and one line from each of the `chatters`. What the app sent to join is left out of `sent`.

`connecting.json`, `joined_before.json` and `leaving_early.json` start sooner, right after chat opens, and leave nothing out.

## given

All optional.

| Field | Meaning |
| --- | --- |
| `signedInAs` | a login, or null for signed out |
| `settings` | saved settings that differ from the defaults |
| `blocked`, `chatters` | logins blocked, names that already wrote |
| `emotes`, `bttvEmotes`, `ffzEmotes` | the channel's 7TV, BTTV and FFZ emotes. Its 7TV set is called `emote-set-1` |
| `ownEmotes` | what Twitch answers for each emote set the server names |
| `history` | what the recent messages service answers. `"fails"` means it doesn't |
| `historyAnswersAfter`, `sevenTvAnswersAfter` | seconds until that answer comes |
| `sharedWith`, `guestEmotes` | channel ids that share this chat, and the 7TV emotes of guest 3003 |
| `moderator` | signed in with the extra permission to moderate |
| `mergedAs` | the open tab's channel id, when several tabs are merged into one list |

## when

`after` lets that many seconds pass before the rest of the step. Everything else happens at once.

| Step | Meaning |
| --- | --- |
| `server` | the chat server sends these lines, exactly as written. A list is one frame |
| `serverRepeats` | one frame with `line` repeated `times`, `{n}` counting from 1 |
| `connection` | `drops` (no goodbye), `closes` (with one), `goes silent` (open, but answers nothing), `is refused` and `is accepted` (what later tries meet) |
| `sevenTv`, `sevenTvConnection` | the same for the 7TV line. A list is several frames |
| `userTypes`, `userReplacesText` | types into the text field with the cursor at the end, or changes its text without touching it, like a menu does |
| `userMovesCursor` | puts the cursor after that many characters |
| `userSends` | types the text and sends it, so a message that isn't confirmed stays in the text field |
| `userSendsText` | sends what is in the text field |
| `userMergesChats` | shows the merged view, so this chat's own list leaves the screen |
| `userPicksEmote`, `userPicksSuggestion` | taps an emote in the emote menu, or in the row of suggestions above the text field |
| `userOpensDeleted` | taps a deleted message to read it |
| `videoLag` | the player measured that the video is this many seconds behind |
| `user...` | what the person does. Touches are in points from the top left |

The chat server answers a `PING :<text>` from the app with `:tmi.twitch.tv PONG tmi.twitch.tv :<text>`, unless it `goes silent`.

Between two steps, wait until the app and the server have read everything sent so far and every request has its answer. Time stands still while you wait.

## then

| Field | Meaning |
| --- | --- |
| `shown` | the lines in the chat, oldest first, as `Name: text`. Lines from the app or the server have no name |
| `howMany`, `first`, `last` | the same list, when it is long |
| `missed` | messages waiting because the person is reading back |
| `kept`, `oldestKept` | every line in memory, drawn or not, joining included |
| `removed` | which messages are marked, and as what |
| `timeline` | each status line about the connection or the delay, with the seconds since the start |
| `sent` | what the chat server got, in order. After each message the app sends `PING :sent-<n>` to learn whether the line is alive, which is left out |
| `tries`, `openLines` | connections asked for so far, and open ones, 7TV included |
| `sevenTvTries` | the tries for the 7TV line alone |
| `sending` | whether a message still waits for its confirmation |
| `typed`, `notification`, `vibrations` | the text field, the notice above it, and how the phone buzzed |
| `cursor` | how many characters are before the cursor |
| `emoteChoices`, `chatterChoices` | what the app suggests while typing |
| `canUnban` | which of 1001 (Rowan), 1002 (Hazel) and 1003 (Aspen) can have their ban or timeout lifted |
| `found` | names in the chatter list, after searching |
| `emotes` | emotes that turn into pictures in chat, by name |
| `otherNames` | what those emotes are called elsewhere, when a channel gave them a name of its own |
| `channelEmotes` | the 7TV emotes the emote menu lists under Channel, not under Global |
| `asks...` | what the app requested: how often, or for which ids |
| `emotesInLast` | emotes the app itself marked as pictures in the last line |
| `opened` | deleted messages whose text shows |
| `joinedBefore` | whether this chat ever got a welcome |
| `reports` | errors sent to the crash service |
| `sleepLeft`, `sleepFinished` | seconds left, and how often the timer ended |

Other fields say what they mean. `rejections.json` is a plain table: send a message, let each notice arrive, and see whether the app takes the message back.

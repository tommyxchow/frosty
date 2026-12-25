# The phone's own video player

The `native_*.json` cases are short stories about one open channel. Rowan's channel opens at 0, then the events in `when` happen at their times, in seconds. Read "the player" as whatever plays video on the phone (AVPlayer, ExoPlayer), and "the viewer" as the person watching.

Times are to the nearest tenth of a second. When something falls on the same tenth, the event comes first, then what the app asks of Twitch, then what it asks of the player, then what it asks of Android's small window, then what is shown.

## `given`

| Word | Means | When left out |
| --- | --- | --- |
| `channel` | what Twitch says about the channel: `live`, `offline`, or `unreachable` when it can't be asked | `live` |
| `channelTakes` | how long Twitch takes to answer that, in seconds | 0 |
| `permission` | what Twitch says when asked to play: `granted`, `refused`, `web token expired`, `web token failing` | `granted` |
| `permissionTakes` | how long Twitch takes to answer that, in seconds | 0 |
| `loads` | whether the player takes the stream: `work` or `fail` | `work` |
| `webToken` | the viewer signed in on Twitch's own page, so the app holds their web token | no |
| `phone` | `ios` or `android` | `ios` |
| `ready` | false when the player's view hasn't appeared yet | true |
| `playing` | true when the first picture came at 1. What was asked up to then is left out of `asks` and `checks` | false |
| `qualities` | what the player finds in the stream, lowest first | none |
| `subscribersOnly` | qualities Twitch keeps for subscribers | none |
| `behind` | seconds behind live, as the player measures it | unknown |
| `saved` | the last quality picked, by channel | none |
| `settings` | saved settings that differ from the defaults | none |
| `chatDelayBefore` | the chat delay left over from the last channel, in seconds | 0 |
| `autoPictureInPicture` | whether this Android can start picture in picture by itself | true |

`settings`, and what they are when left out:

| Setting | Means | When left out |
| --- | --- | --- |
| `showVideo` | show the video, not only the chat | true |
| `defaultToHighestQuality` | always start in the best quality | false |
| `toggleableOverlay` | holding the video turns the buttons over it on and off | false |
| `autoSyncChatDelay` | hold chat back by as much as the video is behind live | false |

## `when`

- `player`: something the player reports.
  - `play`, `pause`, `buffering`, `loading`, `completed` (the stream ran out) and `error` are its state. `error` can carry a `message`, a `code`, and the `statusCode` of the request that failed. The code `mediaServicesWereReset` is how an iPhone says that its media services restarted and the player is of no more use.
  - `ready`: the player's view has appeared. Cases without `ready: false` leave this out.
  - `qualities`: the player lists the qualities of the stream again, and they `are` these.
  - `ad starts`, `ad ends`: an ad that Twitch put in the stream.
  - `picture in picture starts`, `picture in picture stops`: on an iPhone, by button or by itself.
  - `goes quiet`: from now on the app waits for an answer to a quality change or to how far behind live it is, until the player `answers again`.
- `lockScreen`: the viewer pauses or plays from the lock screen. The app hears only that the player paused or plays, never who did it.
- `tap`, `hold`, `pick`: something the viewer does. A tap on `refresh` is the only thing called refreshing. When the app does it, the stream is loaded afresh.
- `app`: `comes back` after being in the background.
- `videoOn`: the viewer turns the video on or off, and off leaves only the chat.
- `leave`: the viewer leaves the channel.
- `android`: Android's picture-in-picture window opens or closes. An iPhone says this through `player`.
- `channel`, `channelTakes`, `permission`, `loads`, `behind`: the answer is different from now on.
- `offers`: the player finds other qualities in the next stream it loads.

## `then`

- `asks`: what the app asks of Twitch and the player, in order. The list is complete up to the last time a case mentions, or `until`.
  - `permission`: ask Twitch to play, signed in as the `viewer` or as a `guest`
  - `load`: hand the player the stream
  - `play`, `pause`, `jump to live`, `shut down`: ask the player
  - `quality`: ask the player to switch `to` this one. `Auto` lets it choose
  - `start picture in picture`, `stop picture in picture`: open or close the small window
  - `allow automatic picture in picture`, `forbid automatic picture in picture`: whether the phone may open the small window by itself when the viewer goes to another app
  - `window button`: make the button in Android's small window `play` or `pause`
- Four things are asked too but aren't listed: how far behind live the player is, the live setup, the lock screen's text, and the channel's picture. `shows` has them where they matter. Checks of the channel are in `checks`.
- `checks`: when the app asks Twitch whether the channel is live. When the answer is no, it asks again 2 seconds later before it believes it.
- `shows`: what the viewer sees at a time, in the table below.
- `vibrations`, `reports`: vibrations and crash reports, over the whole case. The app also reports every request to Twitch that fails, which `reports` leaves out.
- `stillWaiting`: how long each wait still running right after `leave` was set for, in seconds. Left out, there must be none. What is listed is Twitch being slow, or the 2 seconds before it is asked again whether a channel ended. At the end of the case nothing may be left.
- `uncaughtError`: exactly one error got away and went to the crash reports.

| `shows` | Means |
| --- | --- |
| `loading` | the spinner is up |
| `paused` | the button shows play. True until the first picture |
| `covered` | no picture yet, only black |
| `controls` | the buttons over the video are showing |
| `controlsAllowed` | they may show at all. Holding the video changes this |
| `error` | the message over the video |
| `title` | the stream's title |
| `offline` | Twitch said that the channel is offline. With no answer from Twitch this stays false, though the viewer sees the same picture as for an offline channel |
| `player` | the video is on screen |
| `quality`, `qualities` | the one picked, and all to pick from |
| `subscribersOnly` | the qualities marked as for subscribers |
| `audioOnly` | sound without video was picked |
| `latency` | how far behind live, as shown |
| `chatDelay` | how many seconds chat is held back to match the video |
| `pictureInPicture` | the small window is open |
| `lockScreen` | what the lock screen names |
| `pictureAsked` | how many times Twitch was asked for the channel's picture |
| `address`, `signature`, `headers` | where the stream is loaded from, Twitch's signature in that address, and the headers sent with it |
| `playsByItself` | the player was told to start as soon as it can |
| `setUpForLive` | the player was told that this is a live stream, and to keep 2 seconds of video ready |
| `webTokenKept` | the viewer is still signed in with their web token |

## What the cases can't show

Refreshing, and every time the app loads the stream afresh, also checks the channel, unless the last check was less than 5 seconds ago. That limit reads the phone's real clock, which hardly moves in these tests, so it always looks too soon and `checks` never has it. A refresh on an offline channel therefore ends the loading state after 2 seconds on a phone, once Twitch has said so twice.

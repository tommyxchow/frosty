# The phone's own video player

The `native_*.json` cases are short stories about one open channel. Rowan's channel opens at 0, then the events in `when` happen at their times, in seconds. Read "the player" as whatever plays video on the phone (AVPlayer, ExoPlayer), and "the viewer" as the person watching.

Times are to the nearest tenth of a second. When something falls on the same tenth, the event comes first, then what the app asks of Twitch, then what it asks of the player, then what is shown.

## `given`

| Word | Means | When left out |
| --- | --- | --- |
| `channel` | what Twitch says about the channel: `live`, `offline`, or `unreachable` when it can't be asked | `live` |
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

## `when`

- `player`: something the player reports. `play`, `pause`, `buffering`, `loading`, `completed` (the stream ran out) and `error` are its state. `error` can carry a `message`, a `code`, and the `statusCode` of the request that failed.
- `tap`, `hold`, `pick`: something the viewer does.
- `app`: `comes back` after being in the background.
- `videoOn`: the viewer turns the video on or off, and off leaves only the chat.
- `leave`: the viewer leaves the channel.
- `android`: Android's picture-in-picture window opens or closes. An iPhone says this through `player`.
- `channel`, `permission`, `loads`, `behind`: the answer is different from now on.

## `then`

- `asks`: everything the app asks of Twitch and the player, in order. The list is complete up to the last time a case mentions, or `until`.
  - `permission`: ask Twitch to play, signed in as the `viewer` or as a `guest`
  - `load`: hand the player the stream
  - `play`, `pause`, `jump to live`, `quality`, `shut down`, and the picture-in-picture ones: ask the player
- `checks`: when the app asks Twitch whether the channel is live.
- `shows`: what the viewer sees at a time. `covered` means no picture yet, `controls` means the buttons over the video, `player` means the video is on screen, and `latency` is the text shown.
- `vibrations`, `reports`: vibrations and crash reports, over the whole case.
- `uncaughtError`: an error got away and went to the crash reports.

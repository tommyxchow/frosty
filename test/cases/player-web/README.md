# The web player

What Frosty's web player does. It shows Twitch's own player page and controls it by running scripts on it, and the page answers with messages.

Each case starts with a person on the channel of `mapletree`, and `then` holds only the lines that matter to it.

| File | `given` starts from |
| --- | --- |
| `opening`, `controls`, `playback`, `quality`, `latency`, `settings-while-watching`, `stream-checks`, `picture-in-picture`, `closing` | a playing video, unless `so far` says otherwise |
| `page-start`, `page-controls`, `page-quality`, `page-latency` | a loaded page, where the scripts really run |
| `stream-info` | what Twitch answers, one after another |
| `chat-delay` | the delay chat has now |
| `uptime-clock` | nothing |

## Given

- `so far`: `the channel is opening` means no page yet, and `the page has loaded` means no frame yet. In both, `then` counts everything since the channel opened. Without it the video plays, and `then` counts only what the case caused.
- `settings`: saved settings. The rest have their defaults.
- `phone`: `iPhone` or `Android`, where it matters. `shrinks by itself` is false on an Android older than 12, and `has picture-in-picture` on one older than 8.
- `twitch`: `live`, `offline` or `unreachable`.
- `last quality`: what the person picked before, by channel.
- `page`: what is on the page, in the `page-` files. `twitch_page.mjs` lists what it can be.

## Time

`after` is in seconds. The clock starts when the channel opens, and loading takes no time, so "`after` 5" is when the controls hide.

`person repeatedly` does something that many times in a row.

## Controls

`controls shown` is what the player remembers, not all a person sees. The screen always draws the controls while the video is paused, loading or has no stream info, and draws none in chat only. So "count as hidden" means they hide as soon as the video plays and is shown.

## Messages from the page

| In a case | Channel | Text |
| --- | --- | --- |
| `the video is playing` | `VideoPlaying` | anything |
| `the video is paused` | `VideoPause` | anything |
| `picture-in-picture started` | `PipEntered` | anything |
| `picture-in-picture ended` | `PipExited` | anything |
| `{"latency": "5s"}` | `Latency` | the reading |
| `{"qualities": [...]}` | `StreamQualities` | a JSON list of names |

## Scripts to the page

`asked of the page` lists the scripts in order, each by what it is for, like `hide the Twitch controls`. The exact script is free to change. What it has to do to a page is in the `page-` files.

Those run the scripts with `node` on a made-up Twitch page, `test/screens/channel/video/twitch_page.mjs`. A Swift or Kotlin player that keeps the scripts can load that page too: it is plain JavaScript that takes one JSON command per line.

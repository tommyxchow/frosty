# Video and chat

Read this before changing `lib/screens/channel/`. It covers what one file can't show you. The comments in the stores cover the rest.

```
channel.dart (VideoChat)
├── NativeVideoStore or VideoStore     both are a VideoPlayerInterface
│     └── ChatLatencySync ── writes ──> SettingsStore.syncedChatDelay
└── ChatTabsStore                                   │ read as effectiveChatDelay
      └── one ChatStore per open tab  <─────────────┘
            ├── ChatAssetsStore        this channel's emotes and badges
            └── GlobalAssetsStore      shared by every channel
```

## The two players

- `useNativePlayer` picks one when the channel opens. The native player is the default (AVPlayer on iOS, ExoPlayer on Android). `VideoStore` drives Twitch's web player by running JavaScript in a web view.
- A fix in one is often needed in the other. Look at both before you call it done, and say so when only one has the problem.
- What both can do goes in `VideoPlayerInterface`. What only the native one can do goes in `NativeVideoPlayerInterface`.
- `showVideo` off is chat-only mode. The player goes away: no sound, no picture-in-picture, and no chat delay.
- The two Twitch tokens aren't interchangeable. Twitch's API (Helix) takes the sign-in token as `Bearer`. Native playback (GQL and Usher) takes the web cookie. Never send the sign-in token there.

## Chat

- A chat line goes from the socket to `_handleIRCData`, then `messageBuffer`. `addMessages` moves it to the screen every 200 ms, and waits while a finger rests still on the list or the user has scrolled up. Chat can bring 50 lines a second, so don't add work per message or per row.
- A tab makes its `ChatStore` when it's first opened. Merged chat reads from every open tab, so a change to messages needs a look there too.
- Whatever a store starts, its `dispose` stops: timers, reactions, sockets, listeners. Leaving a channel is where this app has leaked most.

## Testing it

`test/README.md` has the helpers. A real `ChatStore` runs against a fake chat server, and both player stores run against a fake phone.

- Parsing is in `lib/models/irc.dart`, with its cases in `test/cases/irc/`.
- Decisions go in a small class of their own, tested without the store, like `BannedUserTracker`, `ChatInteractionPause`, and `ChatLatencySync`.

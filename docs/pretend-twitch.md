# The pretend Twitch and the walks

A robot opens a test build of Frosty, signs in, reads and writes in chat, and loses its connection, on Android and on iPhone. It never meets the real Twitch. The app asks a small program in `pretend-twitch/` instead, over the network, so nobody needs an account or a secret.

```
 Maestro ──taps──▶ test build of Frosty ──http and chat──▶ pretend Twitch
    └───────────── "drop chat", "expire sign-ins" ───────────────▲
```

## What is guarded

Each walk is a file in `.maestro/walks/`, starts with a fresh app, and signs in through Frosty's own login screen.

- **`sign-in`**: signing in, and still being signed in after the app was closed.
- **`followed-channels`**: the live channels somebody follows and no others, then the ones that aren't live.
- **`read-chat`**: opening a channel, and seeing what people write while it's open.
- **`send-and-reply`**: sending a message, then answering somebody else's.
- **`chat-drops`**: chat goes away for a while and comes back by itself.
- **`message-not-sent`**: a message that never arrives stays in the box and can be sent again.
- **`expired-sign-in`**: a sign-in that ran out says so, and signing in again brings everything back.
- **`search-and-setting`**: finding a channel by part of its name, and a setting that stays after a restart.

## What isn't

- **Twitch changing something.** The pretend Twitch keeps saying what Twitch said when we wrote it down. The drift check below catches part of that.
- **Video.** There is none, so a live channel looks like one whose stream just ended.
- **Twitch's own login page**, with its password, its codes, and signing in with Google.
- **Ad-free video for subscribers.** It uses the login page's cookies, which only the real one has.
- **Speed.** Both phones are pretend too, and run a debug build.

`docs/release.md` has the short list to try by hand before a release.

## Running it

On GitHub:

- **Android** runs for each pull request that touches the app. Two emulators share the walks, which takes about 10 minutes.
- **iPhone** runs when asked, for a branch that's pushed, and takes about 20 minutes. `walks` takes one or more names, or `all`:

  ```bash
  gh workflow run ios-simulator.yml --ref "$(git branch --show-current)" -f walks=all
  ```

Both keep the pictures and the results for 14 days. For a walk you added or changed, use `-f times=10`: one that fails now and then is worse than none.

On your own computer, with [Bun](https://bun.sh), [Maestro](https://maestro.mobile.dev) and an Android emulator:

```bash
export ALLOW_DEBUG_SIGNED_RELEASE=1          # a debug build stops without a signing key otherwise
flutter build apk --debug --dart-define=TEST_SERVER=10.0.2.2:4000 --dart-define=CLIENT_ID=pretend
adb install build/app/outputs/flutter-apk/app-debug.apk
bun pretend-twitch/walks.ts read-chat        # or no name, for all of them
```

`10.0.2.2` is how an emulator finds the computer it runs on. To look around by hand, start only the server with `bun pretend-twitch/server.ts` and open the app. In a second window you can tell it to misbehave:

```bash
curl localhost:4001/pretend -d '{"do": "drop chat", "seconds": 20}'
```

It also knows `lose a message`, `say`, `be slow`, `fail`, `expire sign-ins`, `wait for chat` and `reset`. They are in `orders` in `server.ts`.

## Its answers

They are JSON in `pretend-twitch/data/`, one entry for each call. An answer has every field the real one has, and names where its shape comes from in `source`: a page of Twitch's reference, or a real answer with made-up people put in. The rest of an entry says when the answer fits:

- **`scope`** and **`needs`**: the permission and the parameters it's refused without.
- **`filter`**, **`search`** and **`only`**: which records come back for which parameters.
- **`realCall`**: what the drift check asks, when that isn't the call itself.
- **`{2 hours ago}`** in a value is filled in when the app asks.

An app that asks for something with no entry fails the walk, and the run's summary names it.

`bun test pretend-twitch` checks it against the shared cases in `test/cases/`: every call in there has an answer, every record has the fields the app reads, and chat says the same lines. So when a fact about Twitch changes, change the case first.

## When the real Twitch changes

`twitch-drift.yml` runs on the 1st of each month, or by hand with `bun pretend-twitch/drift.ts`. It fails when something changed, and names the call. It compares the API and the chat tags with Twitch's reference, and really asks everything that answers without a sign-in: the emote services, chat as a guest, the start of 7TV's live updates, and the refusals.

Two addresses have no public page for apps like this one: `gql.twitch.tv`, which hands out the permission to watch, and `usher.ttvnw.net`, which hands out the video. No spec can prove those. The check asks the first one as a guest and compares the answer. The second one is only tried by hand.

## What a store build does

Every address the app talks to is in `lib/addresses.dart`. A debug build with `TEST_SERVER` asks that server for all of them. A store build doesn't look at the setting, and `test/addresses_test.dart` proves it. `pr-check.yml` proves it again on a finished release build.

## What a rewrite keeps

Everything but `lib/addresses.dart`, as long as the words on screen stay the same. The walks find things by those words, and the pretend Twitch only knows the network, so neither can tell Dart from Swift or Kotlin. A new app needs one thing: a test build that takes its addresses from the build, with the real host first in the path. `https://api.twitch.tv/helix/users` becomes `http://<server>/api.twitch.tv/helix/users`.

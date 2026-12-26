# The pretend Twitch and the walks

A robot opens a test build of Frosty, signs in, reads and writes in chat, and loses its connection, on Android and on iPhone. It never meets the real Twitch. The app asks a small program in `pretend-twitch/` instead, over the network, so nobody needs an account or a secret.

The app can still open web pages, like a link in chat. So on GitHub neither phone can reach Twitch or the emote services at all: the emulator can't look up any name, and the Mac has the name of every service the app uses blocked. Both check that before the first walk. On your own computer, start the emulator with `-dns-server 127.0.0.1` for the same.

```
 Maestro ──taps──▶ test build of Frosty ──http and chat──▶ pretend Twitch
    └───────────── "drop chat", "expire sign-ins" ───────────────▲
```

## What the walks go through

Each walk is a file in `.maestro/walks/` that starts with a fresh app and signs in through Frosty's own login screen. The comment at its top says what somebody does in it and what should happen. `.maestro/changes.json` lists all of them by the pull request they belong to, with the pictures they take, the files of the app each one goes through, and what is left for a person.

A walk takes a picture before it checks what's on it, so one that stops still shows why. What a walk can't check, like a gap where an emote should be, goes into `look` in that file. The report then asks whoever reads it to look.

## Running them

| | On GitHub | On your own computer |
| --- | --- | --- |
| **Android** | `gh workflow run android-walks.yml --ref <branch>` | see below |
| **iPhone** | `gh workflow run ios-simulator.yml --ref <branch> -f walks=all` | needs a Mac |

The branch has to be pushed. Which walks run:

- **All of them:** as above. Both build the app once and share the walks between phones. Android takes about 20 minutes. The iPhone takes three Macs, and longer, so use it once Android is green.
- **One or a few:** `-f walks="read-chat moderate"`, on either.
- **Only those a change touches:** a pull request that touches the app does this on Android by itself. For an iPhone, ask which they are first:

  ```bash
  gh workflow run ios-simulator.yml --ref <branch> -f walks="$(bun pretend-twitch/walks.ts --touched origin/main --list)"
  ```

- **With a before and an after:** add `-f before=main`. The same steps first take pictures of `main`'s app, and then the new app goes over it while somebody is signed in. `beforeShows` has the words that have to be on such a picture, so one of a wrong screen is never shown.
- **On another Android:** `-f image="system-images;android-36;google_apis;x86_64"`. Without it, it's Android 14 without Chrome.

A walk finds what it taps by its words or its name, so it works on a phone of any size. Something without either is missing a name for people who use a screen reader too, so give it one in the app.

For a walk you added or changed, use `-f times=10`: one that fails now and then is worse than none. Add it to `.maestro/changes.json` too, or `bun test pretend-twitch` fails.

**The result** is the run's artifact `report`: a `report.md` with its pictures and recordings beside it, kept for 14 days. `gh run download <run> -n report -D <folder>` gets it. The run's summary has the same text without pictures. If your network can't download artifacts, add `-f print=true`, which also writes the pictures to the log of the job Report, and get them out of there:

```bash
gh api repos/tommyxchow/frosty/actions/jobs/<job>/logs | bun pretend-twitch/from-log.ts build/from-log
```

On your own computer you need [Bun](https://bun.sh), [Maestro](https://maestro.mobile.dev) and an Android emulator:

```bash
export ALLOW_DEBUG_SIGNED_RELEASE=1          # a debug build stops without a signing key otherwise
flutter build apk --debug --dart-define=TEST_SERVER=10.0.2.2:4000 --dart-define=CLIENT_ID=pretend
# With no name it's all of them, and --touched origin/main in its place works too.
bun pretend-twitch/walks.ts --app build/app/outputs/flutter-apk/app-debug.apk read-chat
bun pretend-twitch/report.ts build/walks     # makes build/report
```

`10.0.2.2` is how an emulator finds the computer it runs on. To look around by hand, start only the server with `bun pretend-twitch/server.ts` and open the app.

## What it can be told

A walk, or you in a second window, can tell the server what to do. It listens for that on a port of its own, 4001, so it can come back from being offline:

```bash
curl localhost:4001/pretend -d '{"do": "drop chat", "seconds": 20}'
```

- **Faults:** `go offline` and `go online`, `be a hotel` (wifi whose own page answers everything), `drop chat`, `lose a message`, `be slow`, `fail`, `break video`, `expire sign-ins`, and `leave out` a permission. `behave` ends `be a hotel`, `be slow`, `fail`, `leave out`, and `break video` for the next videos.
- **People:** `say`, `talk a lot` (a crowd of up to 300) and `be quiet`, `delete`, `silence`, `silence the crowd`, `allow only emotes`, `end stream`, `unfollow`.
- **Things to see:** `show video`, `have emotes`, `add an emote`.
- **The rest:** `reset` starts over, `wait for chat`, `wait for a new video`, `wait`. All of them are in `orders` in `server.ts`, with what they take.

The login page has three answers: the account of Willow, who moderates Rowan's channel, Hazel's account, and no.

## What isn't guarded

- **Twitch changing something.** The pretend Twitch keeps saying what Twitch said when we wrote it down. The drift check below catches part of that.
- **Twitch's own login page**, with its password, its codes, and signing in with Google.
- **Ad-free video for subscribers.** It uses the login page's cookies, which only the real one has.
- **Speed, sound and heat.** Both phones are pretend too, and run a debug build. The stream is twenty seconds with a counter in the picture, over and over.

`left` in `.maestro/changes.json` has the whole list, and each report ends with it. `docs/release.md` has the short list to try by hand before a release.

## Its answers

They are JSON in `pretend-twitch/data/`, one entry for each call. An answer has every field the real one has, and names where its shape comes from in `source`: a page of Twitch's reference, or a real answer with made-up people put in. The rest of an entry says when the answer fits:

- **`scope`** and **`needs`**: the permission and the parameters it's refused without.
- **`filter`**, **`search`** and **`only`**: which records come back for which parameters.
- **`realCall`**: what the drift check asks, when that isn't the call itself.
- **`{2 hours ago}`** in a value is filled in when the app asks.

An app that asks for something with no entry fails the run, and the report names it.

`bun test pretend-twitch` checks it against the shared cases in `test/cases/`: every call in there has an answer, every record has the fields the app reads, and chat says the same lines. So when a fact about Twitch changes, change the case first.

## When the real Twitch changes

`twitch-drift.yml` runs on the 1st of each month, or by hand with `bun pretend-twitch/drift.ts`. It fails when something changed, and names the call. It compares the API and the chat tags with Twitch's reference, and really asks everything that answers without a sign-in: the emote services, chat as a guest, the start of 7TV's live updates, and the refusals.

Two addresses have no public page for apps like this one: `gql.twitch.tv`, which hands out the permission to watch, and `usher.ttvnw.net`, which hands out the video. No spec can prove those. The check asks the first one as a guest and compares the answer. The second one is only tried by hand.

## What a store build does

Every address the app talks to is in `lib/addresses.dart`. A debug build with `TEST_SERVER` asks that server for all of them. A store build doesn't look at the setting, and `test/addresses_test.dart` proves it. `pr-check.yml` proves it again on a finished release build. The pretend Twitch itself is not part of the app: nothing in `lib/` or `pubspec.yaml` names it.

## What a rewrite keeps

Everything but `lib/addresses.dart`, as long as the words on screen stay the same. The walks find things by those words, and the pretend Twitch only knows the network, so neither can tell Dart from Swift or Kotlin. A new app needs one thing: a test build that takes its addresses from the build, with the real host first in the path. `https://api.twitch.tv/helix/users` becomes `http://<server>/api.twitch.tv/helix/users`.

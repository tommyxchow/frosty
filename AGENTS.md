# Frosty

A Twitch app for iOS and Android, made with Flutter: live video, and chat with 7TV, BTTV, and FFZ emotes. State is MobX. The website is in `web/`, with its own `AGENTS.md`.

Read the one your work needs, first:

- `docs/channel.md` before changing video or chat, in `lib/screens/channel/`.
- `docs/running.md` before running the app on an emulator or a phone.
- `docs/native-and-packages.md` before changing `pubspec.yaml`, `android/`, or `ios/`.
- `docs/release.md` before cutting a store or GitHub release.
- `docs/pretend-twitch.md` before changing sign-in, `lib/addresses.dart`, `pretend-twitch/`, or `.maestro/walks/`, and to see any change to the app working on a phone screen without an account.

## Never

- **Print a secret.** That means `.env`, `android/key.properties`, and the raw output of `flutter run`: a debug build prints the Twitch client secret, and this network's public IP once a channel opens. `docs/running.md` has a command that hides both.
- **Sign in to Twitch**, in the app or in a browser. Check things as a guest and say what still needs an account. In an app Tommy signed in to, don't chat, follow, block, or moderate, since it's real.
- **Touch release signing**: the keystore, `ios/fastlane/Matchfile`, the `release-*` environments, or a `v*` tag, unless the task is the release itself.
- **Put something private in a file, a commit, or a screenshot.** The repo is public.

## Commands

```bash
flutter pub get
flutter analyze
flutter test                         # all of it, a few minutes
flutter test test/path/to/file.dart
dart run build_runner build          # after changing a MobX store or a @JsonSerializable model
```

Commit the `.g.dart` files that `build_runner` changes, and never edit them by hand. A stale one passes `analyze` and the tests, then fails the PR.

The Flutter version is pinned in `pubspec.yaml` under `environment.flutter`, and CI reads it there. Bump only that field.

Don't run `dart format` on a folder. Many files on `main` aren't formatted, and your change would drown. Format only files you add, and ones that were already clean.

## Before a pull request

Run `flutter analyze` and the tests for what you changed. CI then runs every test, checks the `.g.dart` files, and builds a release APK, in about 10 minutes. It also walks through the app on an Android emulator, against a pretend Twitch. It doesn't check `web/`.

New or changed logic (stores, API clients, parsing, utils) ships with tests, and touching tested code means extending its tests. Pure UI or config may skip them.

## Where things are

- `lib/apis/`: API clients. Each extends `BaseApiClient`, and `main.dart` hands them out, so a widget uses `context.twitchApi`.
- `lib/models/`: data from Twitch and the emote services.
- `lib/screens/{feature}/`: screens, with their stores beside them or in `stores/`.
- `lib/stores/`: only what the whole app shares. Don't add a feature's store here.
- `pretend-twitch/`: a made-up Twitch that a test build asks, so it can sign in and chat without an account.
- `test/` mirrors `lib/`. What the app does is plain JSON in `test/cases/`, and the fakes are in `test/support/`.

Put state, reactions, and actions in a store when that leaves the widget only drawing. `lib/screens/home/search/search_store.dart` is a good one to copy: it cancels its timer and its reaction in `dispose`.

Read `test/README.md` before writing a test. It says which fake to use for HTTP, chat, the players, and the phone.

## Gotchas

- Changing the default of a setting that already shipped reaches only new installs, because all settings are saved each time the app opens. Migrate it, like `_migrateNativePlayerDefault`.
- The `deleteAll()` in `main.dart` looks redundant, but sign-ins can outlive an uninstall. Don't remove it.
- Don't remove the `ALLOW_DEBUG_SIGNED_RELEASE` branch in `android/app/build.gradle.kts`. Real releases must still fail if `key.properties` is missing.

## iPhone without a Mac

`ios-simulator.yml` builds a pushed branch on a GitHub Mac, runs a Maestro flow from `.maestro/` in the iPhone simulator, and returns the flow's pictures and a video. In Bash, on macOS or Windows:

```bash
run=$(gh workflow run ios-simulator.yml --ref "$(git branch --show-current)" -f flow=home | grep -oE '[0-9]+$')
gh run watch "$run" --exit-status >/dev/null; gh run download "$run" -D "build/ios-simulator/$run"
```

- `flow=home` saves the Top page, and `flow=tour` walks through eight screens and takes about three minutes longer. To check something else, add a flow to `.maestro/` on your branch and name it in `flow`. Start it like `home.yaml`: `start.yaml` gets past the first screens, and `both-looks.yaml` saves a screen in light and dark. After a tap that slides to another screen, add `waitForAnimationToEnd`, since a tap during the slide can do nothing. A flow finds things by the text on screen or a `Semantics` label, never by a widget `Key`, so it still works if the app is rewritten.
- The repo is public, so anyone can see a run's logs, pictures, and videos. Never sign in to an account in a flow. To check something signed in, run the walks with `-f walks=all`, which sign in to a pretend Twitch. For the real one, use the Android emulator or TestFlight, where Tommy signs in by hand.
- It's a debug build on a simulator, so judge speed, video playback, and push on a real iPhone. Keep a flow off live channels unless the check needs one: a playing stream makes every step about ten times slower.
- A change to only Dart code reuses the last native build. After a change to `pubspec.*` or `ios/`, a branch's first run takes about five minutes longer.

`ios-testflight.yml` puts `main`, or a branch named `testflight/<name>` with no other slash, on Tommy's iPhone through TestFlight. It sends a build to Apple, so start it only when Tommy asks. Pushing a `testflight/<name>` branch starts it, and a newer push replaces the older run. `main` is started by hand: `gh workflow run ios-testflight.yml`. By hand, `-f dry_run=true` signs and builds, and sends nothing.

- A branch's code can read the signing keys. If a run waits for Tommy's approval on GitHub, give them the link, and never approve it yourself, through the API or a browser.
- A run uses the branch's own copy of the workflow, so start the branch from the current `main`.

## Claude reviews

Claude reviews a PR by `tommyxchow` from a branch in this repo when it opens and after each push. Any other PR, bots and forks included, waits until `tommyxchow` comments `/review`. On their own PR that asks for another look at the whole diff. A change of only docs, generated files, lockfiles, or images is skipped.

What a review looks for and how it's worded is in `.github/claude-review.md`. Change it there, not in the workflow or the script, and run `node --test scripts/claude-review.test.mjs` after changing the script.

# Frosty

A Twitch app for iOS and Android, made with Flutter: live video, and chat with 7TV, BTTV, and FFZ emotes. State is MobX. The website is in `web/`, with its own `AGENTS.md`.

Read the one your work needs, first:

- `docs/channel.md` before changing video or chat, in `lib/screens/channel/`.
- `docs/running.md` before running the app on an emulator or a phone.
- `docs/native-and-packages.md` before changing `pubspec.yaml`, `android/`, or `ios/`.
- `docs/release.md` before cutting a store or GitHub release.

## Never

- **Print a secret.** That means `.env`, `android/key.properties`, and the raw output of `flutter run`: a debug build prints the Twitch client secret, and this network's public IP once a channel opens. `docs/running.md` has a command that hides both.
- **Sign in to Twitch**, in the app or in a browser. Check things as a guest and say what still needs an account. In an app Tommy signed in to, don't chat, follow, block, or moderate, since it's real.
- **Touch release signing**: the keystore, `ios/fastlane/Matchfile`, the `release-*` environments, or a `v*` tag, unless the task is the release itself.
- **Put something private in a file, a commit, or a screenshot.** The repo is public.

## Commands

```bash
flutter pub get
flutter analyze
flutter test                         # all of it, about a minute
flutter test test/path/to/file.dart
dart run build_runner build          # after changing a MobX store or a @JsonSerializable model
```

Commit the `.g.dart` files that `build_runner` changes, and never edit them by hand. A stale one passes `analyze` and the tests, then fails the PR.

The Flutter version is pinned in `pubspec.yaml` under `environment.flutter`, and CI reads it there. Bump only that field.

Don't run `dart format` on a folder. Many files on `main` aren't formatted, and your change would drown. Format only files you add, and ones that were already clean.

## Before a pull request

Run `flutter analyze` and the tests for what you changed. CI then runs every test, checks the `.g.dart` files, and builds a release APK, in about 10 minutes. It doesn't check `web/`.

New or changed logic (stores, API clients, parsing, utils) ships with tests, and touching tested code means extending its tests. Pure UI or config may skip them.

## Where things are

- `lib/apis/`: API clients. Each extends `BaseApiClient`, and `main.dart` hands them out, so a widget uses `context.twitchApi`.
- `lib/models/`: data from Twitch and the emote services.
- `lib/screens/{feature}/`: screens, with their stores beside them or in `stores/`.
- `lib/stores/`: only what the whole app shares. Don't add a feature's store here.
- `test/` mirrors `lib/`, with shared replies in `test/fixtures/`.

Put state, reactions, and actions in a store when that leaves the widget only drawing. `lib/screens/home/search/search_store.dart` is a good one to copy: it cancels its timer and its reaction in `dispose`.

To test HTTP, use `DioAdapter` from `http_mock_adapter` with full addresses. For the rest use `mocktail`.

## Gotchas

- Changing the default of a setting that already shipped reaches only new installs, because all settings are saved each time the app opens. Migrate it, like `_migrateNativePlayerDefault`.
- The `deleteAll()` in `main.dart` looks redundant, but sign-ins can outlive an uninstall. Don't remove it.
- Don't remove the `ALLOW_DEBUG_SIGNED_RELEASE` branch in `android/app/build.gradle.kts`. Real releases must still fail if `key.properties` is missing.

## Claude reviews

Claude reviews a PR by `tommyxchow` from a branch in this repo when it opens and after each push. Any other PR, bots and forks included, waits until `tommyxchow` comments `/review`. On their own PR that asks for another look at the whole diff. A change of only docs, generated files, lockfiles, or images is skipped.

What a review looks for and how it's worded is in `.github/claude-review.md`. Change it there, not in the workflow or the script, and run `node --test scripts/claude-review.test.mjs` after changing the script.

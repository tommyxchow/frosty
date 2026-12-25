# AGENTS.md

Flutter Twitch client for iOS and Android. MobX with `build_runner`. The landing page is `web/` (own `AGENTS.md`). Flutter is pinned in `pubspec.yaml` `environment.flutter` — bump that one field; CI reads it via `flutter-version-file`.

## Commands

```bash
flutter pub get
flutter run --dart-define-from-file=.env   # local; .env is gitignored
flutter run --dart-define=CLIENT_ID=ID --dart-define=SECRET=SECRET
flutter analyze
flutter test
flutter test test/path/to/file.dart
dart run build_runner build   # after MobX / @JsonSerializable changes
```

`--delete-conflicting-outputs` is ignored as of build_runner 2.15. Don't add it.

## Layout

- `lib/apis/` — API clients extend `BaseApiClient`
- `lib/models/` — data models; `@JsonSerializable` ones commit `.g.dart`
- `lib/screens/{feature}/` — screens; feature stores in co-located `stores/`
- `lib/stores/` — global stores only (`global_assets_store.dart`)
- `test/` mirrors `lib/`; shared fixtures in `test/fixtures/`

Don't add top-level store files or standalone API classes. Canonical MobX store: `lib/screens/settings/stores/auth_store.dart`. Extract state, reactions, and actions into stores when it keeps widgets on rendering.

New or changed logic (stores, API clients, parsing, utils) ships with tests; extend existing tests when touching tested code. Pure UI or config may skip. HTTP: `http_mock_adapter` (`DioAdapter`) with full URLs. Otherwise `mocktail`.

## Gotchas

- Commit regenerated `.g.dart` files. Never edit them. CI fails the PR if they're stale.
- `main.dart` secure-storage `deleteAll()` looks redundant; it handles Android/iOS storage surviving uninstall. Don't remove it.
- `flutter_secure_storage` stays on v9 (v10 shipped in 5.0.0 and was reverted in 5.0.1 over an Android 14 startup freeze). That also holds `package_info_plus` v9, `device_info_plus` v12, and `wakelock_plus` 1.5 (win32). Don't jump them in a drive-by upgrade.
- Git-pinned forks in `pubspec.yaml` (`extended_text_field`, `better_native_video_player`, `simple_pip_mode`) carry patches. Don't swap them back to pub.dev.
- `android/gradle.properties`: keep `android.builtInKotlin=false` and `android.newDsl=false` so plugins that still apply KGP build on AGP 9.
- `ios/Runner/AppDelegate.swift` is customized (`CookieExtractorPlugin` + `FlutterImplicitEngineDelegate`). Flutter will not auto-migrate UIScene; don't replace the delegate with the template.
- `android/.../MainActivity.kt` extends `PipCallbackHelperActivityWrapper` and registers `CookieExtractorPlugin` by hand. Don't revert it to `FlutterActivity`.
- Helix OAuth (`Bearer`) and the Twitch web GQL cookie are different tokens. Native playback uses the cookie; don't send the Helix token to GQL/Usher.
- `syncedChatDelay` is runtime-only (`includeFromJson/toJson: false`). Don't persist it with the other settings.
- Don't remove the `ALLOW_DEBUG_SIGNED_RELEASE` branch in `android/app/build.gradle.kts`. Real releases must still fail if `key.properties` is missing.

## iPhone without a Mac

`ios-simulator.yml` builds a pushed branch on a GitHub Mac, runs a Maestro flow from `.maestro/` in the iPhone simulator, and returns the flow's pictures and a video. In Bash, on macOS or Windows:

```bash
run=$(gh workflow run ios-simulator.yml --ref "$(git branch --show-current)" -f flow=home | grep -oE '[0-9]+$')
gh run watch "$run" --exit-status >/dev/null; gh run download "$run" -D "build/ios-simulator/$run"
```

- `flow=home` saves the Top page, and `flow=tour` walks through eight screens and takes about three minutes longer. To check something else, add a flow to `.maestro/` on your branch and name it in `flow`. Start it like `home.yaml`: `start.yaml` gets past the first screens, and `both-looks.yaml` saves a screen in light and dark. After a tap that slides to another screen, add `waitForAnimationToEnd`, since a tap during the slide can do nothing. A flow finds things by the text on screen or a `Semantics` label, never by a widget `Key`, so it still works if the app is rewritten.
- The repo is public, so anyone can see a run's logs, pictures, and videos. Never sign in to an account in a flow. To check something signed in, use the Android emulator or TestFlight, where Tommy signs in by hand.
- It's a debug build on a simulator, so judge speed, video playback, and push on a real iPhone. Keep a flow off live channels unless the check needs one: a playing stream makes every step about ten times slower.
- A change to only Dart code reuses the last native build. After a change to `pubspec.*` or `ios/`, a branch's first run takes about five minutes longer.

`ios-testflight.yml` puts `main`, or a branch named `testflight/<name>` with no other slash, on Tommy's iPhone through TestFlight. It sends a build to Apple, so start it only when Tommy asks. Pushing a `testflight/<name>` branch starts it, and a newer push replaces the older run. `main` is started by hand: `gh workflow run ios-testflight.yml`. By hand, `-f dry_run=true` signs and builds, and sends nothing.

- A branch's code can read the signing keys. If a run waits for Tommy's approval on GitHub, give them the link, and never approve it yourself, through the API or a browser.
- A run uses the branch's own copy of the workflow, so start the branch from the current `main`.

## Claude reviews

`.github/workflows/claude-review.yml` reviews a PR by `tommyxchow` from a branch in this repo when it opens and after each push. Every other PR, bots and forks included, is reviewed only when `tommyxchow` comments `/review` on it; on their own PR that asks for another look at the whole diff. A change of only docs, generated files, lockfiles, or images is skipped.

What a review looks for and how it's worded is in `.github/claude-review.md`. Change it there, not in the workflow or the script.

## Releases

When cutting a store or GitHub release, read `docs/release.md` and follow it. That playbook is repo-local, not a global skill. `assets/release-notes.md` keeps about three consecutive versions; drop from the oldest end, never skip.

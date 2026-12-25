# Running the app

Read this before running Frosty on an emulator or a phone. The commands are the same on Windows and macOS. On Windows run them in Git Bash.

## Android

```bash
flutter emulators                    # what's installed
flutter emulators --launch <id>
flutter devices                      # the emulator's id, like emulator-5554
ALLOW_DEBUG_SIGNED_RELEASE=1 flutter run -d <device> --dart-define-from-file=.env 2>&1 | sed -uE 's|(https?://[^ ?#]*)[?#][^ ]*|\1?hidden|g'
flutter screenshot -d <device> -o build/screen.png
adb -s <device> shell am start -a android.intent.action.VIEW -d https://twitch.tv/<channel> com.tommychow.frosty
```

The last one opens a channel straight away.

- **Keep the `sed`**, also on `adb logcat`. It hides what comes after the `?` in a web address. Without it your output holds the Twitch client secret and, once a channel opens, a signed stream address with this network's public IP in it. Never add `-v` to `flutter run`, which prints the secret in base64.
- **Always pass `-d` with an emulator.** A debug build has the same app id as the one from the store. On a phone with the store app, `flutter run` uninstalls it first, and its sign-in and settings are gone. Ask before using a phone.
- **`.env` isn't in git**, so a fresh worktree or a cloud machine doesn't have it. Copy it from the main checkout without opening it. With no copy, leave out `--dart-define-from-file`: the app opens, but nothing from Twitch loads.
- **Stay in debug.** Profile and release builds send crash reports and analytics to the real Firebase project.
- **Debug is slow.** Don't judge stutter by it, and don't judge video by an emulator. Say it needs a phone.

A guest can open Top, search, and any channel, and read chat. Following, sending, and moderating need an account, so leave those for Tommy.

## Hot reload from an agent

The `dart` MCP server can hot reload, read errors, and look through the widgets of a running app. Add `--print-dtd` to `flutter run` and connect it to the address that prints.

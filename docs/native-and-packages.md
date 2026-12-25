# Packages and native projects

Read this before changing `pubspec.yaml`, `android/`, or `ios/`. Each of these looks like something to clean up, and isn't.

## Packages

- **`flutter_secure_storage` stays on 9.** Version 10 shipped in 5.0.0 and came back out in 5.0.1, because the app froze at startup on Android 14. Version 11 can't read the sign-ins people already have. Moving is its own task, tested on a slow phone.
- **That also holds `package_info_plus` at 9, `device_info_plus` at 12, and `wakelock_plus` at 1.5**, which would need a newer `win32`.
- **Three packages are forks with our patches**: `extended_text_field`, `better_native_video_player`, and `simple_pip_mode`. Don't swap them for the ones on pub.dev.
- **`better_native_video_player` and `simple_pip_mode` follow a branch, not a fixed commit**, so `flutter pub upgrade` can bring in new player or picture-in-picture code. Say so when it does.

## Android

- Keep `android.builtInKotlin=false` and `android.newDsl=false` in `android/gradle.properties`. Several plugins, `better_native_video_player` among them, still apply the Kotlin Gradle plugin themselves, and AGP 9 only builds those with both flags.
- `MainActivity.kt` extends `PipCallbackHelperActivityWrapper` and registers `CookieExtractorPlugin` by hand. Don't turn it back into a plain `FlutterActivity`.

## iOS

- `AppDelegate.swift` registers `CookieExtractorPlugin` and already uses scenes (`FlutterImplicitEngineDelegate`). Don't replace it with Flutter's template.

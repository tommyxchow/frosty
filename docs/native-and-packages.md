# Packages and native projects

Read this before changing `pubspec.yaml`, `android/`, `ios/`, or `packages/`. Each of these looks like something to clean up, and isn't.

## Packages

- **`flutter_secure_storage` stays on 9.** Version 10 shipped in 5.0.0 and came back out in 5.0.1, because the app froze at startup on Android 14. Version 11 can't read the sign-ins people already have. Moving is its own task, tested on a slow phone.
- **That also holds `package_info_plus` at 9, `device_info_plus` at 12, and `wakelock_plus` at 1.5**, which would need a newer `win32`.
- **A package with a `git:` address is a fork with our patches.** Don't swap it for the one on pub.dev. One without a fixed commit follows a branch, so `flutter pub upgrade` can bring in new code. Say so when it does.

## Android

- Keep `android.builtInKotlin=false` and `android.newDsl=false` in `android/gradle.properties`. Several plugins, `better_native_video_player` among them, still apply the Kotlin Gradle plugin themselves, and AGP 9 only builds those with both flags.
- `MainActivity.kt` extends `PipCallbackHelperActivityWrapper` and registers `CookieExtractorPlugin` by hand. Don't turn it back into a plain `FlutterActivity`.

## iOS

- `AppDelegate.swift` registers `CookieExtractorPlugin` and already uses scenes (`FlutterImplicitEngineDelegate`). Don't replace it with Flutter's template.

## The video player

The native player is in `packages/better_native_video_player`. It began as [the package of that name](https://github.com/plug-and-pay/flutter-native-video-player), version 0.4.11, and is ours now, so newer versions and docs of the original don't describe it.

- **Keep its `LICENSE`.** It holds the original authors' notice, and Flutter puts it in the app.
- **The Swift code is in `ios/Classes`.** The folders under `Sources` are links to it, which Windows may show as small text files. Leave those alone.
- **`flutter test` alone skips its tests.** The Dart ones are `flutter test packages/better_native_video_player/test/native_video_player_method_channel_test.dart`. The other two files there failed before the move too, because they never fake the phone's video view. After a `flutter build apk`, the Kotlin ones are `cd android && ALLOW_DEBUG_SIGNED_RELEASE=1 ./gradlew :better_native_video_player:testDebugUnitTest`. The Swift code has none.
- **Don't run `flutter pub get` inside it.** Flutter then rewrites its `analysis_options.yaml`. The one for the app covers it.

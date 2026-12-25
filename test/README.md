# Tests

`flutter test` runs everything, and `flutter test test/path/to/file.dart` runs one file. The folders mirror `lib/`, plus:

- `cases/`: what the app does, as JSON that any language can read
- `support/`: fakes and helpers

## Shared cases

When something goes in and something comes out, the example goes in `cases/<area>/<topic>.json`, and the Dart test only runs it. This one is from `cases/chat/names.json`:

```json
{
  "name": "a name in other letters is shown with the login",
  "given": { "displayName": "テスト", "login": "rowan" },
  "then": { "shown": "テスト (rowan)" },
  "note": "Most people can't type or read it, so the login says who it is."
}
```

A file is a list of these. `name`, `given` and `then` are required. The rest is optional:

- `when`: a list of what happens in order, like `[{"after": 0.2, "server": "PING"}]`
- `note`: why it works this way
- `bug`: the case records what the app does today, but it looks wrong. Say what it should do. Whoever fixes it changes `then` and removes `bug`.

Write a name as a plain sentence about what a user or a server would see. Leave out Dart class names, widgets and packages. Write times as seconds or ISO strings, never "now".

The Dart side:

```dart
runCases('chat/names', (c) {
  expect(getReadableName(c.given['displayName'], c.given['login']), c.then['shown']);
});
```

Some mistakes only show on a whole screen, and no short `given` can set that up. Those are in `<area>/known-bugs.json`, with `given`, `when` and `then` in plain words, and one Dart test acts each out by name:

```dart
runWidgetCase('home/known-bugs', 'a failed refresh hides the streams from before', (tester, c) async { ... });
```

Each case becomes a test with the same name, and a failure starts with the file and the case. The loader refuses an empty file, a repeated name and an unknown field, and `support/cases_test.dart` fails on a file that no test runs.

**From Swift or Kotlin**, read the same files. Decode the list, loop over it, and call your own code with `given` (and each step of `when`):

- Swift Testing: `@Test(arguments: try load("chat/names")) func names(_ c: Case) { #expect(readableName(c.given) == c.then.shown) }`
- Kotlin with JUnit 5: `@TestFactory fun names() = load("chat/names").map { dynamicTest(it.name) { assertEquals(it.then.shown, readableName(it.given)) } }`

`given` and `then` keep the same fields through a file, so each file needs one small type. A few fields hold different kinds of values and need a type that takes any JSON: `result` and `everyFailure` in `api/`, `history` in `chat/connecting`, and `fontSize` in `sign-in/settings-reading`, where one save is broken on purpose. Treat `bug` cases as a choice: copy today's behavior or fix it.

## Helpers

| To test | Use |
| --- | --- |
| a function | `runCases` in `cases.dart`, or `runWidgetCases` when a case needs time or the app |
| a screen, a store or chat | `withApp` in `test_app.dart` |
| an API client | `fakeHttp()` in `fake_http.dart` |
| emotes, badges and shared chats | `offer`, `answerEmoteSets`, `answerUserEmotes` and `answerSharedChat` in `fake_emotes.dart` |
| an error nobody in the app handles | `crashesFrom` in `uncaught.dart` |
| one plugin | its own function in `fake_phone.dart`, like `fakeSecureStorage()` |
| a timer on its own | `fakeAsync` from `fake_async.dart` |

`withApp` starts a signed-out app with real stores and closes it afterwards. Only the edges are fake:

```dart
testWidgets('chat shows a message', (tester) async {
  await withApp(tester, settings: {'chatDelay': 0.0}, (app) async {
    await app.signIn();
    final chat = app.openChat();
    final server = app.sockets.chat;
    await tester.pumpUntil(() => server.received.length == 4, waitingFor: 'the app to join');
    server.send('${chatLine('Good morning')}\r\n');
    await tester.pumpUntilCaughtUp(server.latest);
    // ...
  });
});
```

- **HTTP**: `app.http.mock.onGet('https://full.url', ...)`. The last answer to a URL wins, a request nobody answers fails, and `app.http.requests` has everything the app sent. Emotes and badges start out empty. `app.http.offline = true` cuts the network.
- **Sockets**: `app.sockets.chat` and `.events` (live 7TV changes) can `send`, turn away new connections with `refusing = true`, and end an open one with `latest.close()` or `latest.drop()`. They also serve every picture, as one see-through pixel.
- **Phone**: `app.phone` has storage, cookies, web views, the native player, picture-in-picture, links, clipboard, vibration, crash reports and the rest.
- **Screens**: `app.show(screen, size:, dark:, textScale:, rightToLeft:)`, or `app.showWholeApp()` for startup, onboarding and deep links.
- **The phone's buttons**: `tester.showNavigationBar()` before the screen opens, then `tester.expectLastClearOfNavigationBar(row, list: list)` for a list that has to scroll clear of them.
- **Records**: `userJson()`, `streamJson()`, `emote()`, `chatLine()` and others in `records.dart`.
- **A store you make yourself**: pass its dispose to `app.onClose(...)`, or its timers fail the test.

The app remembers a profile picture's address for the whole test file, so a test that counts those requests needs a login no other test uses.

## Time

Inside `testWidgets` the clock stands still until you pump it. So `await tester.pump(const Duration(seconds: 8))` waits out a timer for free, and a plain `await` on a request hangs. Wrap those in `tester.pumpThrough(...)`. `pumpUntil` is only for sockets and pictures, which are real.

With a chat open, use `app.passTime(...)` for anything over a minute. A long `pump` gives the server no chance to answer the app's pings, so the app hangs up.

`DateTime.now()` ignores the pumped clock, so the code that compares times takes a clock that a test can pass:

- `app.openChat()` gives chat the pumped clock by itself, or another one as `now`.
- `VideoStore`, `NativeVideoStore`, `StreamInfoPoller`, `StreamsList`, `Categories` and their stores take `now`. Pass `tester.binding.clock.now`.
- Anything else still reads the real clock, like the time live on a stream card. Give it a start time counted back from `DateTime.now()`.

`Platform.isIOS` and `Platform.isAndroid` are both false on a computer. The two players take `operatingSystem`, `ios` or `android`. Anywhere else those branches don't run.

A chat line's `tmi-sent-ts` is shown in local time, so compare it with the same moment turned local, never with a fixed "12:00".

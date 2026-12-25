# API cases

How to read these files from another language. The format they share with every other case is in [`test/README.md`](../../README.md).

Most files describe one call: `streams_and_categories`, `people`, `signing_in`, `chat`, `moderating`, `emote_services`, `playback_token`, `errors`, `when_a_call_fails`, `who_gets_which_token`, `every_request` and `request_timing`.

**`given`**

- `session`: who is using the app. Left out means signed in, with the token `FAKE-APP-TOKEN` and the web cookie `FAKE-WEB-COOKIE`. `signed out` has only `FAKE-ANONYMOUS-TOKEN`, and `never opened before` has nothing.
- `call` and `with`: what the app wants, like `top streams`.
- `servers`: the answers, in the order the requests arrive. Each has a `status` with an optional `body` (JSON) or `text`, or it `fails` before any answer. Its content type is `application/json` unless `type` says otherwise.

**`then`**

- `requests`: every request that leaves the app, in order, and no others. `query` holds the values before they are escaped, and a list means the name is repeated. `at` is how many seconds after the call it is sent, and left out means at once.
- `headers`: only what differs from `every_request.json`, with names in lowercase. **A request without `authorization` must not have one.**
- `result` or `error`. The error's `message` is shown to the user. The kind `unreadable reply` is a failure that code expecting an API error doesn't catch.
- `crashReports`: left out means nothing is reported.

`{client id}` and `{client secret}` stand for the app's own. They are empty in a plain `flutter test`, so to see that they aren't swapped, run it with `--dart-define=CLIENT_ID=FAKE-ID --dart-define=SECRET=FAKE-SECRET`.

In `when_a_call_fails`, each call goes through every failure in `errors.json`. `is passed on` means it ends with the error given there.

In `expired_sign_in`, `permissions` is what the user's token may do, and `null` means nobody is signed in. After signing in, every server gives the status in `everyServerAnswers`. Each step of `when` happens after the one before is done, and the calls in one `theAppAsksFor` go out together, with the arguments they have in `when_a_call_fails`. `then` is what is on the screen at the end.

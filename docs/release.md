# Release — version, notes, tag, then stores

Cut a GitHub + Play + App Store release from `main`. Not a changelog dump. Not a docs rewrite.

Flow: **preflight → bump + notes → commit on `main` → tag → wait for workflows → publish the GitHub draft.**

The tag is the mechanical trigger. This file is the judgment pass around it.

## Preflight

Main CI green on current `HEAD`. Then `gh workflow run "Release dry-run"` on that `main` — the monthly heartbeat is not enough after a toolchain bump.

Click any pending Apple agreement first (`developer.apple.com/account`, then App Store Connect Business) or the iOS job 403s. There is no API for that. On Play, glance Console Home and **Policy and programs > App content** (`Needs attention`); a banner about the Developer Distribution Agreement or a new declaration can block the AAB the same way.

Then ask Tommy to try the real app for about five minutes. The walks in `docs/pretend-twitch.md` run against a pretend Twitch, which can't show these. Show them this list, and wait for their yes:

- Signing in on Twitch's own page works.
- The channels they follow are there.
- A live stream plays.
- One message they send in chat arrives.

## iOS signing certificate

Apple's distribution certificate lasts a year, and iOS builds can't be signed without a current one. Apps already on the App Store keep working. The monthly **Release dry-run** renews it once it is within 60 days of expiring. It also rebuilds the matching profile every time, and saves both to the private `certificates` repo.

To renew by hand, accept any pending Apple agreement first (see Preflight), then run it from `main`:

```bash
gh workflow run "Release dry-run" -f renew_signing=true
```

GitHub turns off scheduled workflows in a public repo after 60 days without activity. If the monthly run has stopped, turn it back on with `gh workflow enable "Release dry-run"`.

If **Renew iOS signing** fails:

- **"A required agreement is missing or has expired"**: accept it, wait about ten minutes, and run it again. Apple can keep giving this error for a few minutes after you accept, and a second run keeps the certificate the first one saved.
- **The step "Check the certificates repo can be written to"**: the GitHub token in `MATCH_GIT_BASIC_AUTHORIZATION` (environment `release-ios`) expired or is read-only. Make a fine-grained token with Contents read and write on `certificates` only, then store the base64 of `tommyxchow:<token>` there.
- **"was not saved to the certificates repo"**, or **"is not valid, please check end date"**: the save failed. Revoke the distribution certificate it just made at `developer.apple.com/account` if the repo doesn't have it, then run it again.
- **"reached the maximum number of available Distribution certificates"**: revoke an old one at `developer.apple.com/account`, then run it again. Don't use `fastlane match nuke`: it also deletes the profiles of every other app on the account.

## Version

Release commit on `main` is only `pubspec.yaml` (`x.y.z+build`, bump both) and `assets/release-notes.md`. Message: `release vX.Y.Z`.

Features since last tag → minor. Fixes only → patch. Build number +1.

Do not put `AGENTS.md` or other docs in that commit.

## Notes

Write for someone opening the app, not the commit log. Match the latest shipped version's voice (`Added` / `Improved` / `Fixed`). Skip CI, Flutter upgrades, codegen, and anything a user wouldn't notice; the GitHub compare link is the rest.

Keep about three most recent versions, consecutive. Drop from the oldest end. Never skip a version in the middle. GitHub releases keep the full history.

- Features that didn't exist last release. Improvements only for behavior that already shipped — gating a new feature (opt-in permissions, an Enable flow) is not an improvement.
- If you can't remember the user-facing symptom, it doesn't belong.
- `[Android]` / `[iOS]` on platform-only lines. Cluster them: one tagged line at the end of its section, two or more adjacent.
- Credit GitHub PR authors as `(by @user on GitHub)` on each bullet they landed. Not AI, not issue reporters. The GitHub release body strips ` on GitHub` as redundant.

Example shape (from v5.1.0): `Added a new experimental native video player option with quality selection…` not `Bumped better_native_video_player`.

## Tag

```bash
git commit -m "release vX.Y.Z"
git push origin main
git tag vX.Y.Z                 # lightweight, on that commit
git push origin vX.Y.Z         # v*.*.* triggers both workflows
```

Do not `gh release create`. **Draft GitHub release** attaches `frosty-vX.Y.Z.apk` and fills the body from this version's section in `assets/release-notes.md`. **Build and release Frosty** uploads the Play AAB and submits iOS for review (`automatic_release: true`).

When the draft has the APK:

```bash
gh release edit vX.Y.Z --draft=false
```

The README latest-release badge stays stale until that publish. Store listing copy already points at GitHub — don't add per-version Play changelog files.

Do not push the tag until the release commit is on `origin/main`.

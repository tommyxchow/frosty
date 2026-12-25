fastlane documentation
----

# Installation

Make sure you have the latest version of the Xcode command line tools installed:

```sh
xcode-select --install
```

For _fastlane_ installation instructions, see [Installing _fastlane_](https://docs.fastlane.tools/#installing-fastlane)

# Available Actions

## iOS

### ios renew_signing

```sh
[bundle exec] fastlane ios renew_signing
```

Renew the distribution certificate when it is within 60 days of expiring

### ios release

```sh
[bundle exec] fastlane ios release
```

Push a new release build to the App Store

### ios internal

```sh
[bundle exec] fastlane ios internal
```

Send a build to TestFlight, for internal testers only

----

This README.md is auto-generated and will be re-generated every time [_fastlane_](https://fastlane.tools) is run.

More information about _fastlane_ can be found on [fastlane.tools](https://fastlane.tools).

The documentation of _fastlane_ can be found on [docs.fastlane.tools](https://docs.fastlane.tools).

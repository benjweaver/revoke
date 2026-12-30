---
name: verify
description: Build and unit-test Revoke, and list the permission, filter, and link behavior that needs a real run. Use before committing a code change, and when asked to verify a change to this project.
---

# Verify Revoke

"Verified" means the tests pass, the Release build has no compiler warnings, and every
behavior the change touches has been seen in a signed build. Unsigned builds can't load
the network filter, so the first two say nothing about what gets blocked.

## Build and test

Run from the repository root, one `xcodebuild` at a time.

1. `xcodegen generate`
   The `.xcodeproj`, plists, and entitlements are generated from `project.yml`.
2. `xcodebuild test -project Revoke.xcodeproj -scheme Revoke -derivedDataPath build CODE_SIGNING_ALLOWED=NO`
   Proves link takeover and restore, access requests, local network and internet host
   rules, the panel's layout and text contrast, and the columns' bookkeeping. The tests
   don't launch Revoke, but they register made-up apps and the built Revoke with
   LaunchServices for a made-up link scheme.
3. `xcodebuild build -project Revoke.xcodeproj -scheme Revoke -configuration Release -derivedDataPath build CODE_SIGNING_ALLOWED=NO`
   Proves the app and the filter compile with warnings as errors. A one-line
   `appintentsmetadataprocessor` notice about skipped metadata is not a compiler warning.
4. Unregister the builds, so LaunchServices can't hand links to them instead of an
   installed Revoke:
   `for app in build/Build/Products/*/Revoke.app; do /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$PWD/$app"; done`

## Checks that need a real run

These need a signed, notarized build in `/Applications`. Use a clean macOS VM rather
than the developer's own desktop when the machine has one: the app resets permissions,
takes over links, and can stop apps. `Scripts/build.sh` needs Xcode signed in to the
team in `project.yml` and a `notary` keychain profile, and uploads the app to Apple, so
ask before running it. `Scripts/install.sh` also replaces the installed Revoke.

- The filter: Local Network and Internet switched off and on, for the app, a command it
  runs, and a helper it hands to `launchd`. `Scripts/escape-test.sh` automates this; its
  header lists the VM and helper tool it needs.
- Permission columns, Full Disk Access, links, requests, and automatic revocation.
- The panel and settings with VoiceOver and keyboard navigation alone, in light and
  dark, with Reduce Transparency and Increase Contrast. Text contrast is at least 4.5:1;
  `Scripts/contrast.py` measures a screenshot.

## Also required for a change

- Any change to `Filter/` or `Shared/` needs a higher `CURRENT_PROJECT_VERSION` in
  `project.yml`, or macOS keeps running the old extension.
- Before a release, run an adversarial pass: list what a blocked agent, or a child
  process of one, could try to get around the change (another binary or process, a
  disclaimed or orphaned child, another address range or protocol, editing preferences,
  quitting Revoke, reclaiming a link), and try each in the VM.
- Don't run `Scripts/release.sh` to verify a change: it publishes a release.

## Report

Say which commands ran and whether each passed, how many tests ran, whether there were
compiler warnings, whether the filter build number was bumped, which real-run checks
were done and where, and which were not run. Never call the filter verified from the
unit tests or an unsigned build.

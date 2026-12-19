# Build and verify Subtle

Start with the [README](../README.md) for prerequisites and the local commands.
The Swift 6 manifest selects Swift 5 source mode. Run checks on macOS with a
logged-in desktop session for the AppKit checks.

## Local checks

```sh
Scripts/test.sh
Scripts/check-dead-code.sh
```

The first command checks the repository and Xcode source lists, builds Debug,
runs app checks with isolated stores and controlled audio, and runs the shared
scenarios. With full Xcode selected, it also runs XCTest. Set `REQUIRE_XCTEST=1`
to treat a missing XCTest toolchain as a failure.

Use `swift run SubtleVerification` for core scenarios alone. A Command Line Tools
setup can compile guarded test sources while discovering no XCTest methods.
Check `xcode-select -p` if the suite is skipped.

The second command downloads Periphery 3.8.0 on first use. It builds an index,
retains public API, Codable and Objective-C entrypoints, and fails on findings
outside the reviewed baseline. The baseline covers the permission snapshot's
locale and the activity flag used by the separately compiled app checks.
Review new findings individually before changing the baseline.

## Xcode and launch flags

Install XcodeGen with `brew install xcodegen` when regeneration is needed.
Edit `project.yml`, run `xcodegen generate` and inspect the generated diff.
Keep the shared scheme tracked. The project links the package in this checkout.
The default signing identity is ad hoc. Choose your team locally if necessary.

```sh
Scripts/build-app.sh debug
build/Subtle.app/Contents/MacOS/Subtle --skip-onboarding --show-overlay
build/Subtle.app/Contents/MacOS/Subtle --skip-onboarding --open-editor
build/Subtle.app/Contents/MacOS/Subtle --skip-onboarding --open-settings
```

Use one launch command at a time. The overlay flag pins it open.
For local debugging only, `Scripts/build-app.sh debug --no-sandbox` or
`SANDBOX=0` omits the sandbox entitlements. Rebuild normally for privacy checks.

## Release build

Update the app version and build number in `Resources/Info.plist` and match
the version in `Sources/SubtleCore/SubtleCore.swift`. Run the manual CI workflow
for the Xcode scheme, XCTest, static checks and signed release checks.

```sh
SANDBOX=1 Scripts/build-app.sh release --universal
Scripts/check-repo.py build/Subtle.app
```

The bundle check verifies signing, both architectures, metadata, icon and
sandbox entitlements. For distribution, add `--sign "Developer ID Application: …"`
to the universal build. The script enables hardened runtime and timestamping
for that identity. Notarize with `notarytool` and staple the ticket before release.

## Checks on a presentation Mac

- **Permissions.** Open `build/Subtle.app` and use Permissions & Diagnostics
  from the menu bar. Grant microphone access for voice modes and Speech
  Recognition for Voice Sync. If offline dictation is unavailable, enable
  Dictation in System Settings → Keyboard and download the language. Use the
  checklist links to revisit denied permissions.
- **Offline operation.** Disable Wi-Fi and disconnect Ethernet. Present in
  Voice Sync with the language installed. With one instance running,
  `lsof -nP -a -p "$(pgrep -x Subtle)" -i` should show no network sockets.
  A single sample cannot rule out short-lived traffic.
- **Screen sharing.** Share a harmless script using the actual display or
  window capture mode. Check the remote view or recording, including the
  hover strip. Toggle stealth off and back on in Settings → Behavior and
  compare. If the overlay is visible, avoid sharing that display.
- **Focus and shortcuts.** With Keynote, PowerPoint or a browser foregrounded,
  try ⌥⇧T, ⌥⇧Space, ⌥⇧R, ⌥⇧↑, ⌥⇧↓ and ⌥⇧M. Check visibility, playback,
  reset, nudges and mode cycling. Focus should stay with the slides and
  Carbon shortcuts should require no Accessibility prompt. Rebind conflicts in
  Settings → Shortcuts and verify reset restores the defaults.
- **Speech continuity.** Read for at least 90 seconds. Try a continuous
  passage and one with a short pause near a rollover. Listen for repeated
  or missed words and watch for cursor resets, jumps or a frozen status.
- **Audio changes.** Select a USB or Bluetooth microphone, then disconnect
  it while speaking. Confirm recovery or an actionable status. Without a
  working microphone, switch to Fixed WPM or Manual.
- **Display and reading.** Exercise a notched screen, an external display,
  scaling changes and full-screen slides. Check the top edge, reading line,
  contrast, click-through reveal and final line. Confirm the display stays
  awake during playback and is released on pause or close.
- **Editing.** Import text and Markdown into the sandboxed app. Edit, close
  immediately and reopen. Confirm the latest text and selection survived.

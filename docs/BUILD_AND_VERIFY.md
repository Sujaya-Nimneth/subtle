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
scenarios. These cover 12 input changes, 80 simulated speech handoffs, a
7,800-word transcript, display fallback, sharing policy, a blocked atomic
write and simulated disk exhaustion mid-edit. With full Xcode selected, it
also runs XCTest. Set `REQUIRE_XCTEST=1` to require the XCTest toolchain.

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

## Live regression runs

Use a logged-in presentation Mac. Each command builds a temporary, separately
signed SubtleChecks app with the production sandbox, a sample script and isolated
settings. Only the audio runs request microphone access. Offline also needs
Speech Recognition and installed en-US dictation. No command starts sharing,
changes devices, disconnects networks or records the screen.

```sh
Scripts/check-app.sh live preflight
Scripts/check-app.sh live microphones 600
Scripts/check-app.sh live offline 1800
Scripts/check-app.sh live focus
Scripts/check-app.sh live sharing Zoom display
Scripts/check-app.sh live sharing "Google Meet" window
Scripts/check-app.sh live sharing "Microsoft Teams" display
```

- **Preflight** lists display IDs, input count and network path without capture.
  Audio runs default to 600 seconds and accept 120–3600. Read continuously.
  A five-second gap in levels or 20 seconds without progress fails the run.
- **Microphones** runs VAD Pace. Physically unplug and reconnect a USB or
  Bluetooth microphone with a working fallback. Switch the system default
  at least three times, waiting for each recovery message. The runner checks
  input availability, resumed speech and cursor progress.
- **Offline** runs Voice Sync. Disconnect Wi-Fi and Ethernet first. The runner
  monitors the network path, checks on-device availability and requires at
  least two rollovers. Try both pauses and continuous speech across handoffs.
  To sample the production app separately, run
  `lsof -nP -a -p "$(pgrep -x Subtle)" -i` with one instance open. Expect no
  network sockets. A single sample cannot rule out short-lived traffic.
- **Focus** needs two extended displays. Within ten seconds, switch to full-screen
  slides and navigate with the keyboard. The runner checks the foreground app,
  both panel frames and reading position as it moves across displays and back.
  Once the overlay returns, wait four seconds and confirm visibility in Terminal.
- **Sharing** requires a test meeting with a remote observer. Use harmless slides
  and repeat both modes for each client and version you rely on. The client name
  labels the result. Append a preflight display ID to select the shared screen.
  Verify the remote slides and local overlay, hover to reveal controls, then
  report visibility with stealth on, off and on again. Any exposure with stealth
  on fails. A hidden display control is inconclusive. A single-window share can
  hide both states without establishing that stealth works.

## Additional checks on a presentation Mac

- **Permissions.** Open `build/Subtle.app` and use Permissions & Diagnostics
  from the menu bar. Grant microphone access for voice modes and Speech
  Recognition for Voice Sync. If offline dictation is unavailable, enable
  Dictation in System Settings → Keyboard and download the language. Use the
  checklist links to revisit denied permissions.
- **Focus and shortcuts.** With Keynote, PowerPoint or a browser foregrounded,
  try ⌥⇧T, ⌥⇧Space, ⌥⇧R, ⌥⇧↑, ⌥⇧↓ and ⌥⇧M. Check visibility, playback,
  reset, nudges and mode cycling. Focus should stay with the slides and
  Carbon shortcuts should require no Accessibility prompt. Rebind conflicts in
  Settings → Shortcuts and verify reset restores the defaults.
- **Display and reading.** Exercise a notched screen, an external display,
  scaling changes and full-screen slides. Check the top edge, reading line,
  contrast, click-through reveal and final line. Confirm the display stays
  awake during playback and is released on pause or close.
- **Editing.** Import text and Markdown into the sandboxed app. Edit, close
  immediately and reopen. Confirm the latest text and selection survived.

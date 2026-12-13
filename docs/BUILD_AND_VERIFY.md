# Build & Verify Subtle

This guide covers building the app, running the tests, opening the Xcode project,
and verifying the privacy and presentation behaviors end to end.

## Requirements

- macOS 14.0 Sonoma or later (Apple Silicon or Intel)
- Swift 6.0+ toolchain:
  - **Xcode 16+** for the Xcode project, XCTest, and App Store-style signing, or
  - **Swift 6 Command Line Tools** for the package, the local verification runner,
    and `Scripts/build-app.sh`
- XcodeGen is optional; a generated `Subtle.xcodeproj` is included.

The Command Line Tools do not ship XCTest as a Swift module. The XCTest suite is
therefore compiled under full Xcode, while the identical behavioral scenarios run
locally through `SubtleVerification`.

## Quick start

```bash
# Full local verification (105 behavioral checks; XCTest when Xcode is installed)
Scripts/test.sh

# Build a signed release app bundle into build/Subtle.app
Scripts/build-app.sh release

# Launch it
open build/Subtle.app
```

For a faster debug loop:

```bash
Scripts/run-app.sh debug
```

The build script assembles a real `.app` bundle with `Info.plist`, the App Sandbox
entitlements, and the app icon, then ad-hoc signs it. To run without the sandbox
while debugging, pass `--no-sandbox` (in any argument position) or set
`SANDBOX=0`:

```bash
Scripts/build-app.sh debug --no-sandbox
Scripts/build-app.sh --no-sandbox debug
SANDBOX=0 Scripts/build-app.sh debug
```

Build a Universal Binary and verify both architectures:

```bash
Scripts/build-app.sh release --universal
lipo -archs build/Subtle.app/Contents/MacOS/Subtle   # arm64 x86_64
```

Sign with a distribution identity instead of ad-hoc. Non-ad-hoc identities
automatically enable the hardened runtime and a secure timestamp:

```bash
Scripts/build-app.sh release --universal \
  --sign "Developer ID Application: Your Name (TEAMID)"
```

The sandboxed build carries `com.apple.security.files.user-selected.read-only`
so Powerbox can grant read access to scripts chosen through the editor's open
panel, in addition to audio input. Network access remains disabled.

## Testing

| Command | What it runs | Requirements |
| --- | --- | --- |
| `Scripts/test.sh` | Verification runner + XCTest if Xcode is selected | CLT or Xcode |
| `swift run SubtleVerification` | 105 framework-free behavioral checks | CLT or Xcode |
| `swift test` | XCTest suite (105 test methods) | Xcode 16+ |

`SubtleCoreTestSupport` contains the scenario bodies once. The XCTest bridges in
`Tests/SubtleCoreTests` and the `SubtleVerification` executable both call into it,
so local and CI behavior cannot drift.

The scenarios cover:

- tokenizer normalization, numbers, currency, percentages, ordinals, times,
  abbreviations, cues (including comments after URLs), headers, paragraphs, and
  source ranges;
- fuzzy matching, normal reading, partial streaming words, stutters, fillers,
  skipped sentences, guarded jumps, stop-word anti-jump protection, ad-lib hold
  and re-lock, homophones, spoken numbers/currency, and recognition rollover;
- transcript synchronization after a manual reset, punctuation-only revisions,
  hyphenated/slashed/ampersand transcript tokens, meridiem times, and the
  deep-revision replay guard;
- VAD, float/int16/int32 PCM levels, transcript overlap merging, and rollover
  planning;
- script CRUD, persistence, corrupt-file recovery, imports, cached script
  statistics, settings decoding/clamping, and hotkey defaults;
- notch, fallback, narrow/short screen, multi-display, and menu-bar-height
  geometry;
- smooth scroll convergence and WPM auto-advance accumulation.

## Xcode project

A generated project is included:

```bash
open Subtle.xcodeproj
```

Select the **Subtle** scheme and run. The project links `SubtleCore` from the local
Swift package. If Xcode reports a signing error, select your team in
**Signing & Capabilities** (the checked-in project is configured for ad-hoc manual
signing), or keep using `Scripts/build-app.sh`.

To regenerate the project after changing `project.yml`:

```bash
brew install xcodegen
xcodegen generate
```

The package also opens directly in Xcode for editing and tests:
`File ▸ Open… ▸ Package.swift`.

### Manual Xcode setup (without XcodeGen)

1. Create a **macOS App** project named `Subtle`, interface **SwiftUI**, language
   **Swift**.
2. Delete the generated `App`/`ContentView` files.
3. Add all files under `Sources/Subtle` to the app target.
4. Add the local Swift package at the repository root and link its `SubtleCore`
   product to the app target.
5. Set **Info.plist File** to `Resources/Info.plist` and **Code Signing
   Entitlements** to `Resources/Subtle.entitlements`.
6. Set the deployment target to macOS 14.0 and the Swift language version to 5.
7. Add a unit-test target and include `Tests/SubtleCoreTests`, linking
   `SubtleCore` and `SubtleCoreTestSupport`.

XcodeGen simply automates these steps.

## Entitlements and signing

The app is sandboxed with only the audio input entitlement:

```xml
<key>com.apple.security.app-sandbox</key><true/>
<key>com.apple.security.device.audio-input</key><true/>
<key>com.apple.security.network.client</key><false/>
```

The build script signs ad-hoc for local use. For distribution:

1. Sign with a **Developer ID Application** certificate.
2. Enable the hardened runtime.
3. Notarize with `notarytool` and staple the ticket.
4. Keep `com.apple.security.network.client` **false**.

The network entitlement is intentionally disabled. Do not add it; on-device
recognition and the rest of the app do not need it.

## First run and permissions

On first launch Subtle shows a checklist:

1. **Microphone** — required for voice sync and VAD pacing.
2. **Speech Recognition** — required for voice sync.
3. **On-device dictation** — the language's offline assets must be downloaded.
   Enable Dictation in **System Settings › Keyboard › Dictation**, then download
   the language.

The checklist has direct deep links to the relevant System Settings panes. If
permissions or assets are unavailable, the app still works in **VAD Pace**,
**Fixed WPM**, and **Manual** modes.

You can reopen the checklist from the menu bar under
**Permissions & Diagnostics…** or from Settings › Advanced.

## Verify offline-only operation

1. Build the app and inspect the signed entitlements:

   ```bash
   codesign -d --entitlements :- build/Subtle.app
   ```

   Confirm `com.apple.security.network.client` is `false` and the sandbox and
   audio-input entitlements are present.

2. Check for open network sockets while the app is running:

   ```bash
   lsof -i -p "$(pgrep -x Subtle)"
   ```

   The command should print no network sockets.

3. Disable Wi-Fi and unplug Ethernet, then launch Subtle and present a script in
   Voice Sync. On-device recognition should continue to work as long as the
   language assets are installed.

4. Optionally watch traffic with `nettop`, Little Snitch, or LuLu. Subtle should
   generate no outbound connections.

5. In Settings › Audio, confirm the on-device dictation row says **Available**.
   If it does not, download the language assets and relaunch.

## Verify screen-share stealth

Stealth mode is on by default and sets `NSWindow.sharingType = .none`.

1. Open Zoom, Microsoft Teams, Google Meet, or OBS and start a screen share or
   recording of the display.
2. Start a presentation in Subtle. The overlay should not appear in the shared
   view.
3. Open Settings › Behavior and turn **Screen-share stealth** off.
4. Start sharing again. The overlay should now be visible in the share.
5. Turn stealth back on.

Notes:

- Stealth targets the macOS window-sharing APIs used by meeting and recording
  apps. Some low-level capture tools may still capture the display; that is a
  limitation of those tools, not a network or privacy leak.
- The hover strip used by click-through mode uses the same sharing type and is
  hidden from shares as well.

## Verify global hotkeys

1. Open Keynote, PowerPoint, or a browser and give it focus.
2. Press each shortcut:

   | Action | Default |
   | --- | --- |
   | Show / hide overlay | ⌥⇧T |
   | Start / pause listening | ⌥⇧Space |
   | Reset to top | ⌥⇧R |
   | Nudge up | ⌥⇧↑ |
   | Nudge down | ⌥⇧↓ |
   | Switch mode | ⌥⇧M |

3. No Accessibility permission prompt should appear. Carbon hotkeys are used
   precisely to avoid it.
4. If a shortcut conflicts with another app, Settings › Shortcuts shows a warning.
   Record a different chord; the recorder requires at least one non-shift
   modifier.
5. Use **Reset to defaults** to restore the original bindings.

## Verify the 60-second recognition rollover

1. Start Voice Sync with a long script.
2. Speak continuously for more than 60 seconds.
3. The cursor must keep advancing; it must not jump back to the top. The status
   text may briefly show **Listening** during the handoff.
4. Pause for about half a second after the session is at least 34 seconds old.
   The planner may roll over during the pause; speech after the pause should
   continue from the current position.
5. Keep speaking through a rollover. The 400 ms overlap plus transcript
   deduplication should prevent duplicated or missing words at the boundary.

## Verify audio route changes

1. Start listening with the built-in microphone.
2. Connect AirPods or a USB microphone and select it in Settings › Audio (or the
   menu bar Microphone submenu).
3. Disconnect the device mid-presentation. The capture manager should rebuild the
   tap with the new hardware format; the overlay status should recover.
4. If the microphone cannot be rebuilt, the status turns red with an actionable
   message. Switch to VAD, fixed-WPM, or manual mode to continue.

## Development launch flags

The app accepts a few hidden flags for UI verification:

```bash
build/Subtle.app/Contents/MacOS/Subtle --skip-onboarding --show-overlay
build/Subtle.app/Contents/MacOS/Subtle --skip-onboarding --open-editor
build/Subtle.app/Contents/MacOS/Subtle --skip-onboarding --open-settings
```

- `--skip-onboarding` suppresses the first-launch checklist.
- `--show-overlay` pins the expanded overlay open.
- `--open-editor` / `--open-settings` open the corresponding windows.

They are development aids; normal launches do not need them.

## Troubleshooting

### `swift test` runs zero tests

The Command Line Tools do not include XCTest. Use `Scripts/test.sh` or
`swift run SubtleVerification`; the same scenarios run there. With Xcode selected
(`sudo xcode-select -s /Applications/Xcode.app`), `swift test` runs the XCTest
suite.

### On-device dictation is unavailable

Open **System Settings › Keyboard › Dictation**, enable Dictation, and download
the language. Subtle shows the same guidance in onboarding and Settings › Audio.
Until then, use VAD Pace, Fixed WPM, or Manual mode.

### Permission prompts do not appear

Launch the assembled `build/Subtle.app`, not the raw SwiftPM executable. TCC
permissions require a bundle identifier and usage descriptions from
`Info.plist`. If a permission was denied, use the deep links in onboarding or
Settings › Advanced to reopen the privacy pane.

### The overlay is not visible over Keynote

Confirm the target display in Settings › Behavior. On a notched MacBook, the
overlay defaults to the built-in display; external displays use the fallback pill.
The panel is above the menu bar and joins all Spaces, including full-screen
presentations.

### The overlay is constrained below the menu bar

The panel overrides `constrainFrameRect` and uses a level above the menu bar. If a
future macOS version changes the menu bar level, raise the offsets in
`NotchPanel.swift`.

### A hotkey does not register

Another app may own the chord. Settings › Shortcuts shows the failing action and
OSStatus. Record a different combination.

### The sandbox blocks a file import

The sandboxed build includes
`com.apple.security.files.user-selected.read-only`, which Powerbox requires for
`.fileImporter`. The editor also calls `startAccessingSecurityScopedResource()`
for the chosen URL. Keep both the entitlement and the scoped access when adding
another import path.

### Xcode cannot resolve the local package

Regenerate the project with `xcodegen generate`, or open `Package.swift` directly.
Ensure the project and package are in the same checkout.

## Release checklist

- [ ] `Scripts/test.sh` passes (105/105)
- [ ] `swift test` passes under Xcode
- [ ] `Scripts/build-app.sh release` succeeds
- [ ] `Scripts/build-app.sh release --universal` reports `arm64 x86_64`
- [ ] Entitlements show sandbox + audio input + user-selected read-only, and
      network client `false`
- [ ] Offline presentation works with Wi-Fi disabled
- [ ] Stealth mode hides the overlay in a real screen share
- [ ] All six hotkeys work while Keynote has focus
- [ ] A 90-second continuous talk survives at least one rollover
- [ ] AirPods/USB microphone swap recovers
- [ ] Version and build numbers bumped in `Resources/Info.plist`
- [ ] Developer ID signing, hardened runtime, notarization, and stapling complete

<p align="center"><img src="assets/icon.svg" width="96" height="96" alt="Subtle icon"></p>

<h1 align="center">Subtle</h1>

<p align="center">A 100% offline teleprompter that lives in your MacBook notch and follows your voice.</p>

---

Subtle is a native macOS presentation teleprompter. It renders a compact, notch-hugging
overlay above every other window, listens to you speak using Apple's **on-device** speech
recognition, and smoothly scrolls your script in real time. There are no accounts, no API
keys, no analytics, and no network access of any kind — the App Sandbox entitlement for
outgoing network connections is explicitly disabled.

## Highlights

- **Notch-native overlay** — borderless `NSPanel` positioned from the hardware notch geometry,
  visible across Spaces and over full-screen Keynote/PowerPoint/browser presentations.
- **Screen-share stealth** — `NSWindow.sharingType = .none` hides the overlay from Zoom,
  Teams, Meet, OBS, and macOS screen recordings (on by default, toggleable).
- **Fully offline voice tracking** — `SFSpeechRecognizer` with
  `requiresOnDeviceRecognition = true` fed by `AVAudioEngine`, with a seamless
  45–50 second session rollover that never drops the cursor.
- **Fault-tolerant alignment** — a pure-Swift `ScriptAlignmentEngine` that handles stutters,
  filler words, skipped sentences, ad-libs, homophones, spoken numbers, currencies, and
  non-spoken stage cues.
- **Graceful fallbacks** — VAD-paced auto-scroll, fixed-WPM, and manual modes keep you
  presenting even if dictation assets are missing or the microphone fails.
- **Menu bar + script library** — write, paste, import, autosave, and switch scripts;
  global Carbon hotkeys work while Keynote has focus.

## Requirements

- macOS 14.0 Sonoma or later (Apple Silicon or Intel)
- Swift 6.0+ toolchain (Xcode 16+ or the Swift 6 Command Line Tools)
- Xcode 16+ (optional for building with the script; required for XCTest and the
  included `.xcodeproj`). The Command Line Tools alone are enough to build the
  package and run the 105-check verification suite.

## Build & Run (SwiftPM)

```bash
# Run the full verification suite (works with Command Line Tools alone)
Scripts/test.sh

# Build a signed Subtle.app (release) into build/Subtle.app
Scripts/build-app.sh release

# Or build and launch in one step
Scripts/run-app.sh debug
```

The build script assembles a proper `.app` bundle with `Info.plist`, the app icon,
and the App Sandbox entitlements, then ad-hoc signs it. For local debugging without
the sandbox, pass `--no-sandbox` (in any argument position) or set `SANDBOX=0`:

```bash
Scripts/build-app.sh debug --no-sandbox
SANDBOX=0 Scripts/build-app.sh debug
```

Build a Universal Binary (Apple Silicon + Intel) and/or sign with a distribution
identity:

```bash
Scripts/build-app.sh release --universal
Scripts/build-app.sh release --universal --sign "Developer ID Application: …"
```

A non-ad-hoc identity automatically enables the hardened runtime and a secure
timestamp. Ad-hoc signing remains the default for local builds.

## Testing

Subtle uses two runners over one shared set of behavioral scenarios:

| Command | Framework | When it runs |
| --- | --- | --- |
| `Scripts/test.sh` | none (framework-free) | always — the default local gate |
| `swift run SubtleVerification` | none | when you want the 105 checks alone |
| `swift test` | XCTest | Xcode 16+ (and the manual CI workflow) |

The Command Line Tools ship XCTest only as a runtime, not as a Swift module, so the
XCTest suite is compiled under full Xcode. `SubtleCoreTestSupport` contains the
scenario bodies once; both the XCTest suite and `SubtleVerification` call into it,
so local runs and CI exercise identical behavior. The XCTest suite covers normal
reading, stutters, fillers, skipped sentences, ad-libs, homophones, spoken
numbers/currency, cues, stop-word anti-jump protection, and recognition rollover.

## Xcode workflow

A generated `Subtle.xcodeproj` is included — open it, select the **Subtle** scheme,
and run. The project links `SubtleCore` from the local Swift package. Regenerate it
after editing `project.yml`:

```bash
brew install xcodegen
xcodegen generate
open Subtle.xcodeproj
```

The package also opens directly in Xcode (`File ▸ Open… ▸ Package.swift`) for editing
and tests. See [docs/BUILD_AND_VERIFY.md](docs/BUILD_AND_VERIFY.md) for the complete
build, offline, stealth, hotkey, and rollover verification guide, and
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the design deep dive.

## Architecture

```
Sources/
├── SubtleCore/                 Pure Foundation — no UI, fully unit-tested
│   ├── Alignment/
│   │   ├── TextNormalizer.swift        Case/diacritic/punctuation folding
│   │   ├── NumberExpander.swift        "2026", "$50", "35%" → spoken words
│   │   ├── CueParser.swift             [PAUSE], // comments, # headers
│   │   ├── ScriptTokenizer.swift       Script → tokens with source ranges
│   │   ├── FuzzyMatcher.swift          Levenshtein + phonetic similarity
│   │   └── ScriptAlignmentEngine.swift Sliding-window cursor alignment
│   ├── Audio/
│   │   ├── VADDetector.swift           RMS voice activity detection
│   │   ├── PCMLevel.swift              Float/int PCM level normalization
│   │   ├── TranscriptAssembler.swift   Overlap-safe session merging
│   │   ├── SpeechSessionPlanner.swift  45–50s rollover policy
│   │   └── AutoAdvanceAccumulator.swift WPM → whole-word advances
│   ├── Models/
│   │   ├── Script.swift                Script document + statistics
│   │   ├── ScriptStatistics.swift      Cached word counts and durations
│   │   ├── ScriptLibrary.swift         Atomic JSON library + recovery
│   │   ├── ScriptStore.swift           Observable wrapper with autosave
│   │   ├── AppSettings.swift           Forgiving Codable preferences
│   │   ├── AppSettingsStore.swift      Observable settings persistence
│   │   └── Hotkey.swift                Key code + modifier model
│   └── Windowing/
│       ├── NotchGeometry.swift         Pure notch/fallback geometry
│       └── SmoothScrollModel.swift     Damped focal-line scrolling
├── SubtleCoreTestSupport/      Shared behavioral scenarios (no test framework)
├── SubtleVerification/         Framework-free local test runner
├── Subtle/                     AppKit + SwiftUI application
│   ├── App/                    Entry point, app state, window lifecycle
│   ├── Windowing/              ScreenGeometry, NotchPanel, window controller
│   ├── Audio/                  Device observer, capture, on-device speech
│   ├── Hotkeys/                Carbon global hotkeys + recorder UI
│   ├── Permissions/            Mic/speech checklist and deep links
│   └── UI/                     Overlay, editor, settings, onboarding
└── Tests/                      XCTest suite for SubtleCore (Xcode/CI)
```

The application is MVVM: `AppState` owns the presentation pipeline; SwiftUI views observe
published state; all alignment and persistence logic lives in `SubtleCore` where it is
covered by deterministic tests. The overlay's script renderer is a single TextKit
`NSTextView` for precise range highlighting and a 60 Hz damped scroll.

## Documentation

- [Architecture](docs/ARCHITECTURE.md) — data flow, threading, alignment, windowing,
  failure handling, and privacy.
- [Build & Verify](docs/BUILD_AND_VERIFY.md) — build, test, Xcode setup, offline
  validation, screen-share stealth, hotkeys, and rollover checks.

## Privacy

- Microphone audio is consumed in memory by the speech recognizer and immediately discarded.
- Speech recognition is forced on-device; the app fails closed rather than using the network.
- Scripts live in the app's sandbox container under
  `Library/Application Support/Subtle`; settings live in `UserDefaults` on this Mac.
- No network client entitlement, no analytics, no telemetry, no third-party SDKs.

## License

MIT — see [LICENSE](LICENSE).

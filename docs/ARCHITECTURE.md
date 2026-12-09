# Subtle Architecture

Subtle is a native macOS teleprompter that lives in the MacBook notch and follows
the speaker's voice entirely on-device. This document explains how the pieces fit
together, where the safety boundaries are, and why the design looks the way it does.

## Design constraints

1. **Offline by construction.** The App Sandbox entitlement for outgoing network
   connections is explicitly `false`. Recognition requests set
   `requiresOnDeviceRecognition = true`. There is no analytics or remote service.
2. **Never lose the cursor.** Audio route changes, a ~60-second recognizer
   degradation, and dropped frames must not reset the script position.
3. **Never crash a live talk.** Invalid hardware formats, revoked permissions,
   silent microphones, and recognizer errors degrade into visible status states or
   fallback modes, never into a modal interruption or a trap.
4. **Stay out of the way.** The overlay is a non-activating panel above the menu
   bar, joins every Space, survives full-screen presentations, and is invisible to
   screen sharing by default.

## Module map

```
Sources/
├── SubtleCore/                       Pure Foundation / CoreGraphics — no UI
│   ├── Alignment/
│   │   ├── TextNormalizer.swift      Case, width, diacritic, punctuation folding
│   │   ├── NumberExpander.swift      Numbers, currency, percent, ordinals, times
│   │   ├── CueParser.swift           [PAUSE], // comments, # headers
│   │   ├── ScriptTokenizer.swift     Source text → tokens with UTF-16 ranges
│   │   ├── FuzzyMatcher.swift        Levenshtein + Soundex + streaming prefixes
│   │   └── ScriptAlignmentEngine.swift
│   ├── Audio/
│   │   ├── VADDetector.swift         RMS VAD with attack/release smoothing
│   │   ├── TranscriptAssembler.swift Overlap-safe session transcript joining
│   │   ├── SpeechSessionPlanner.swift 45–50 s rollover policy
│   │   └── AutoAdvanceAccumulator.swift WPM → whole-word advances
│   ├── Models/
│   │   ├── Script.swift              Document + word count + duration
│   │   ├── ScriptLibrary.swift       Atomic JSON library, import, recovery
│   │   ├── ScriptStore.swift         Observable wrapper with autosave
│   │   ├── AppSettings.swift         Forgiving Codable preferences
│   │   ├── AppSettingsStore.swift    UserDefaults persistence
│   │   └── Hotkey.swift              Key code + modifier model
│   └── Windowing/
│       ├── NotchGeometry.swift       Pure notch / fallback geometry
│       └── SmoothScrollModel.swift   Damped scroll interpolation
├── SubtleCoreTestSupport/            Framework-free behavioral scenarios
├── SubtleVerification/               Local scenario runner
├── Subtle/                           AppKit + SwiftUI application
│   ├── App/                          AppState, app entry, window manager,
│   │                                 presentation activity
│   ├── Audio/                        AudioDeviceObserver, AudioCaptureManager,
│   │                                 OfflineSpeechEngine
│   ├── Hotkeys/                      Carbon global hotkeys + recorder
│   ├── Permissions/                  Mic/speech/on-device checks + deep links
│   ├── Windowing/                    ScreenGeometry, NotchPanel,
│   │                                 NotchWindowController
│   └── UI/                           Overlay, script renderer, editor,
│                                     settings, onboarding, menu bar, theme
└── Tests/SubtleCoreTests/            XCTest bridges over the shared scenarios
```

## Runtime data flow

```
Microphone
   │  AVAudioEngine tap (hardware format)
   ├──────────────► RMS ──► VADDetector ──► level meter / VAD pacing
   │
   └──────────────► SFSpeechAudioBufferRecognitionRequest
                         │
                         ▼
              SFSpeechRecognizer (on-device)
                         │  partial + final results
                         ▼
                TranscriptAssembler
                  (overlap-deduped, cumulative)
                         │
                         ▼
              ScriptAlignmentEngine
                  (sliding window, guardrails)
                         │  cursorIndex
                         ▼
                 AppState (main actor)
                  │              │
                  ▼              ▼
          ScriptTextView     Overlay controls,
          (damped scroll)    status dot, progress
```

The alignment engine never sees audio and the UI never sees recognizer callbacks
directly; both are mediated by `AppState`, which keeps the pipeline testable and
the UI declarative.

## Text pipeline

`ScriptTokenizer` preserves exact UTF-16 ranges into the original script so the
overlay can highlight the written text without re-deriving positions.

- **Normalization** folds case, width, and diacritics, then strips punctuation.
  Apostrophes are removed (`don't` → `dont`) so recognizer variants compare equal.
- **Number expansion** turns `2026`, `$50.50`, `35%`, `1st`, `9:30 PM`, and common
  abbreviations into the words a speaker says. The same expander runs on live
  transcription, so both streams meet in one vocabulary.
- **Cues** (`[PAUSE]`, `// comment`, `# Heading`) are displayed but excluded from
  the token stream. Headers are line-scoped; comments run to end of line; bracket
  cues accept uppercase content plus a small set of known lowercase directions.
- **Expanded tokens** (e.g., `$50` → `fifty`, `dollars`) share the source range of
  the written amount. The overlay highlights the whole amount while either word is
  active.

## Alignment engine

State: a monotonic `cursorIndex` (next token to speak), a lookbehind for repeats,
a lookahead for skips, a pending-jump hypothesis, and a transcript diff.

For each normalized recognized word:

1. **Pending jump confirmation** — if a guarded jump is waiting, the word must
   match the next token in the candidate sequence. Two sequential matches commit
   the jump.
2. **Cursor token** — an exact/fuzzy match at the cursor always wins, which keeps
   common words from dragging the cursor away.
3. **Lookbehind** — matches up to 5 words behind are treated as repeats/stutters:
   they reset the miss counter but never move the cursor backward.
4. **Lookahead** — search up to 28 words ahead.
   - Small skips (≤ 3) commit immediately for content words.
   - Stop words never jump without confirmation.
   - Large jumps require a unique, high-salience word (length ≥ 5, not a stop
     word, frequency 1, score ≥ 0.85) or sequential confirmation.
5. **Misses** — six consecutive unmatched words enter the `holding` state. The
   cursor stays put during ad-libs or pauses and re-locks when the speaker returns
   within the lookahead window.

Similarity is normalized Levenshtein with a Soundex equality bonus and a
streaming-prefix rule, so `their`/`there`, `presentations`, and partial words like
`presen` all match without turning short stop words into false positives.

**Transcript diffing.** `feedTranscript` keeps the last transcript words and
processes only the new or revised suffix. `beginNewRecognitionSession()` clears the
diff without moving the cursor; `synchronizeTranscript(_:)` marks a cumulative
transcript as already processed after a manual reset.

## Audio pipeline

`AudioCaptureManager`:

- Requests microphone permission and verifies a default input device exists.
- Selects the preferred input through `kAudioOutputUnitProperty_CurrentDevice`.
- Reads the input node's output format, falling back to the input format, and
  refuses to install a tap with a zero sample rate or channel count.
- Computes RMS on the audio thread and processes VAD on the main thread.
- Rebuilds the tap after `AVAudioEngineConfigurationChange` or a CoreAudio default
  input change, with a short debounce and a failure callback.
- Reports a silent microphone after six seconds without speech.

`OfflineSpeechEngine`:

- Forces `requiresOnDeviceRecognition = true` and checks
  `supportsOnDeviceRecognition` before starting.
- Feeds buffers through a lock-protected `RecognitionSessionBox` so session
  rollovers are safe from the audio thread.
- Rolls over at 46 seconds, or during a micro-pause after 34 seconds, using a
  400 ms overlap: the new request starts receiving buffers before the old request
  ends, so boundary words are not dropped.
- Commits the old partial transcript, deduplicates the overlap with
  `TranscriptAssembler`, and ignores late results from older generations.
- Recovers from benign recognizer errors with exponential backoff; after five
  failed restarts it stops with an actionable message and the app can switch to
  VAD, fixed-WPM, or manual mode.

## Windowing

`NotchGeometryCalculator` is pure CoreGraphics math. It detects a physical notch
from the auxiliary menu-bar areas, computes the notch rectangle, and produces:

- the collapsed frame (the notch, or a 6 pt strip on non-notch displays),
- the expanded frame (top-flush with the screen, width at least notch + 120),
- a top-edge hover strip,
- a content top inset that respects the taller of the notch and the menu bar.

`NotchPanel` is a borderless, non-activating panel:

- level above the menu bar, `.canJoinAllSpaces`, `.fullScreenAuxiliary`,
  `.stationary`, `.ignoresCycle`;
- never becomes key or main; Escape does not close it;
- overrides `constrainFrameRect` so AppKit does not push it below the menu bar;
- `sharingType = .none` for stealth, and a hover-strip panel for click-through.

Because AppKit suppresses `NSAnimationContext` frame animations for an inactive,
non-activating panel, `NotchWindowController` animates the frame with a 60 Hz task
using ease-out cubic interpolation. This works while Keynote or a browser is the
active app.

Click-through mode keeps the main panel ignoring mouse events; a 10 pt top-edge
strip reveals the controls and temporarily makes the panel interactive. Hovering
the notch itself expands it when click-through is off.

## Presentation state and modes

`AppState` is the main-actor coordinator.

- **Voice Sync** — starts `OfflineSpeechEngine`; transcripts drive the alignment
  cursor.
- **VAD Pace** — starts only `AudioCaptureManager`; a 20 Hz task advances the
  cursor at the configured WPM while VAD reports speech.
- **Fixed WPM** — no microphone; advances continuously at the configured WPM.
- **Manual** — no automatic advance; hotkeys and the overlay controls move the
  cursor.

A `PresentationActivity` token disables display sleep and App Nap while
presenting. Pausing, finishing, failing, or hiding the overlay releases it.
`AppState` also mirrors overlay visibility, applies settings live, refreshes
permissions when the app becomes active or the Mac wakes, and pauses presentation
if the selected script is edited.

## Persistence

- **Scripts** live in `Application Support/Subtle/scripts.json` as a versioned
  envelope. Writes are atomic. A corrupt file is copied to
  `scripts.corrupt-<timestamp>.json` before the app falls back to the welcome
  script. A bare array from an earlier format is still accepted.
- **Settings** live in `UserDefaults` as JSON under `Subtle.settings.v1`.
  Decoding is per-key forgiving: missing, unknown, or malformed values fall back
  to defaults, then values are clamped to safe ranges.
- Autosave is debounced (scripts 500 ms in the editor, 500 ms in the store;
  settings 400 ms). Termination calls `saveNow()` on both stores.

## Threading and safety

| Context | Work |
| --- | --- |
| Main actor | UI, AppState, alignment, VAD processing, window management |
| Audio thread | RMS, appending buffers to recognition requests |
| Speech callback queue | Wrapped immediately in `Task { @MainActor … }` |
| CoreAudio listener queue | Forwards change notifications to the main actor |

The only shared mutable audio state is the recognition request array inside
`RecognitionSessionBox`, protected by `NSLock`. Request swaps hold the same lock as
appends, so a request is never ended while a buffer is in flight.

## Failure handling

| Failure | Behavior |
| --- | --- |
| Mic permission denied | Actionable error; VAD/WPM/manual still available |
| Speech permission denied | Actionable error; overlay status turns red |
| On-device assets missing | Onboarding instructions + fallback modes |
| Invalid input format | Capture refuses to start instead of crashing |
| Device unplugged / AirPods change | Tap rebuilt; capture failure reported if it cannot recover |
| Silent microphone | Status warning after six seconds |
| Recognizer error | Benign errors restart with backoff; repeated failures stop cleanly |
| Corrupt scripts file | Backup + welcome script, never data destruction |
| Empty script | Overlay empty state; Present opens the library |

## Testing

`SubtleCoreTestSupport` holds every behavioral scenario as plain throwing
functions. Two runners execute the same bodies:

- `SubtleVerification` — a framework-free executable that works with the Command
  Line Tools.
- `SubtleCoreTests` — XCTest bridges for Xcode and CI.

The scenarios cover tokenization, numbers/currency, cues, ranges, fuzzy matching,
normal reading, stutters, fillers, skips, guarded jumps, stop-word protection,
ad-lib recovery, homophones, recognition rollover, transcript synchronization,
VAD, transcript merging, rollover policy, script persistence, corrupt-file
recovery, settings decoding/clamping, hotkeys, notch/fallback geometry, smooth
scrolling, and WPM accumulation.

## Privacy

- Audio is consumed in memory and discarded; it is never written to disk.
- Recognition is forced on-device and fails closed if on-device assets are absent.
- Scripts and settings stay in the app's sandbox container and `UserDefaults`.
- The sandbox has audio input but no network client entitlement.
- Stealth mode uses `NSWindow.sharingType = .none` so screen-sharing apps do not
  capture the overlay.

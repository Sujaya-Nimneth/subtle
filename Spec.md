# Role & Objective
Act as a Principal macOS Systems Engineer (Swift, AppKit, SwiftUI, CoreAudio, Speech). Design and build a complete, production-ready, **100% offline-first macOS presentation teleprompter app** that lives seamlessly in the MacBook notch and smoothly advances the script in real time synchronized to the user's voice.

Do not use placeholders, `// TODO` stubs, or mock audio engines. Every file must be complete, compilable in Xcode (macOS 14.0+ Sonoma/Sequoia/Tahoe, Swift 5.10/6, Universal Binary for Apple Silicon & Intel), and engineered to never crash, freeze, or lose sync during a live presentation.

---

# 1. Core Architectural Pillars

### A. Seamless Notch Overlay Window (AppKit + SwiftUI Hybrid)
Build a custom borderless `NSPanel` subclass hosting SwiftUI content:
- **Exact Notch Geometry Detection:** Dynamically calculate the notch frame using `NSScreen.auxiliaryTopLeftArea`, `NSScreen.auxiliaryTopRightArea`, and `safeAreaInsets.top`. Recompute automatically on `NSApplication.didChangeScreenParametersNotification` (display switching, resolution scaling, clamshell mode).
- **Non-Notch & External Display Fallback:** On displays without a physical notch, render a sleek, pill-shaped black island anchored flush to the top-center of the chosen screen. Allow selecting the target screen in settings.
- **Floating Without Stealing Focus:** Configure the panel with `.nonactivatingPanel`, `.borderless`, `canBecomeKey = false` (except when editing inline), `hidesOnDeactivate = false`, and `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`. Set the window level above the menu bar (`NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 1)`) so it cleanly merges with the hardware notch and stays visible over full-screen Keynote, PowerPoint, and browser presentations.
- **Screen-Share Stealth Mode (Default ON):** Set `window.sharingType = .none` so the teleprompter is completely invisible in Zoom, Microsoft Teams, Google Meet, OBS, and macOS screen recordings. Provide a clearly labeled toggle in settings.
- **Fluid Notch States:**
  - **Collapsed/Idle:** Sits invisibly flush inside the notch (or as a minimal 4px indicator strip on non-notch screens) and expands smoothly with a spring animation on hover, hotkey, or playback start.
  - **Expanded/Presenting:** Drops cleanly downward from the notch with curved bottom corners matching Apple's hardware aesthetic, dark translucent/solid black background (`#000000`) to blend seamlessly with the bezel, and a compact width kept centered right beneath the FaceTime camera to prevent horizontal eye darting.
  - **Click-Through Option:** Allow toggling mouse pass-through during playback while keeping a thin hover strip along the top edge to reveal playback controls (Pause, Reset, Mode Toggle, Settings, Close).

### B. 100% Offline-First Speech Recognition Pipeline
Zero network calls, zero API keys, zero cloud telemetry.
- **Primary Engine:** Apple's on-device `SFSpeechRecognizer` with strict verification of `supportsOnDeviceRecognition` and `requiresOnDeviceRecognition = true`, paired with `AVAudioEngine` for low-latency microphone capture.
- **60-Second Session Rollover Safeguard (Critical):** Apple's speech recognizer degrades or terminates after ~60 seconds. Implement an automatic, seamless rolling session manager that cleanly restarts the recognition request every 45–50 seconds (ideally during detected micro-pauses or via brief overlapping task handoff) without dropping words, resetting the script position, or glitching the UI.
- **Audio Hardware Resilience:** Observe `AVAudioEngineConfigurationChange` and default input device changes (e.g., AirPods connecting/disconnecting, USB mic unplugged). Automatically tear down and reattach the input tap cleanly using the hardware's native input format—never crash on sample-rate mismatches.
- **Offline Model & Fallback Handling:**
  - If the user's macOS locale does not yet have on-device dictation assets downloaded, detect this explicitly on launch and show a clear, actionable setup prompt explaining how to enable offline dictation in macOS System Settings.
  - Include an instant, one-click **Fallback Mode** (Voice Activity Detection / VAD-gated auto-scroll using microphone RMS volume + configurable WPM, plus pure manual/auto-pace scrolling) so the user is never stranded before a talk.

### C. Fault-Tolerant Voice-to-Script Alignment Engine
Build a dedicated, thoroughly unit-tested `ScriptAlignmentEngine` (pure Swift, decoupled from UI and audio) that solves real-world speaking imperfections:
- **Text Preprocessing & Normalization:**
  - Tokenize the script into words while preserving exact character ranges for UI highlighting.
  - Strip punctuation, normalize case/diacritics, and expand written numbers, percentages, currencies, and common abbreviations (e.g., `"2026"`, `"$50"`, `"35%"`) into spoken equivalents using `NumberFormatter(.spellOut)` so spoken transcription matches written text.
  - **Non-Spoken Stage Cues:** Automatically parse and visually style cue markers like `[PAUSE]`, `[SMILE]`, `[NEXT SLIDE]`, `// comments`, and Markdown headers (`# Section`) while **excluding them from voice-matching tokens** so the teleprompter advances cleanly past them without expecting the speaker to read them aloud.
- **Sliding-Window Fuzzy Matching:**
  - Maintain a `currentTokenIndex` cursor and search primarily within an asymmetric window (e.g., lookbehind of 5 words for repeats/stutters, lookahead of 20–30 words for skipped phrases).
  - Match using normalized Levenshtein distance / phonetic similarity (handling homophones, filler words like "um/uh", misheard suffixes, and partial streaming words).
  - **Anti-Jump Guardrails:** Prevent false leaps triggered by common stop words ("the", "and", "to"). Require consecutive token confirmation (e.g., 2+ sequential matching tokens or a high-salience unique word) before jumping ahead more than 3 words.
  - **Ad-Lib & Pause Stability:** When the speaker pauses or improvises off-script, smoothly decelerate and hold the current position without jittering. Re-lock seamlessly as soon as the speaker resumes the script within the lookahead window.
- **Smooth Eye-Line Scrolling:**
  - Never jump abruptly word-by-word. Drive a smooth, damped scroll target (60/120Hz via SwiftUI animation / interpolation) that keeps the active word anchored on a consistent **reading focal line** directly below the webcam.
  - Dim already-read words subtly (e.g., 40% opacity), highlight the current word/phrase cleanly, and keep upcoming text crisp and high-contrast.

---

# 2. User Experience, Script Management & Controls

- **Menu Bar App + Companion Script Editor:**
  - Live in the macOS menu bar (`MenuBarExtra`) with quick actions: Toggle Teleprompter, Paste & Present from Clipboard, Open Script Library, Switch Mic Input, Quit.
  - Provide a clean, fast **Script Editor Window** for writing, pasting, or importing `.txt` / `.md` files, managing multiple saved scripts locally (stored as JSON or SwiftData in `Application Support`, with instant autosave), showing live word count and estimated speaking duration.
- **Customization Panel:**
  - Typography: Font size, line height, horizontal margins/column width (narrower = less eye movement), text color, background opacity.
  - Behavior: Voice Sync vs. VAD Pace vs. Fixed WPM vs. Manual, scroll smoothness/responsiveness, alignment strictness, Stealth Mode toggle, mirror mode (optional), target display selector, microphone input picker with live audio level meter.
- **Global Keyboard Shortcuts (Works When Keynote/PowerPoint Has Focus):**
  - Implement global hotkeys (using Carbon `RegisterEventHotKey` so no Accessibility permission prompt is required) with user-customizable bindings:
    - Show/Hide Notch Overlay (`⌥⇧T`)
    - Start/Pause Listening (`⌥⇧Space`)
    - Reset to Top (`⌥⇧R`)
    - Manual Nudge Up / Down (`⌥⇧↑` / `⌥⇧↓`)
    - Switch Voice/Manual Mode (`⌥⇧M`)
- **Presentation Safeguards:**
  - Prevent display sleep and App Nap while actively presenting using `ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .userInitiated], reason: ...)`, and release the assertion immediately on pause/close.
  - Subtle, non-distracting status indicator inside the notch (e.g., tiny green/amber/red dot showing Listening / Paused / Mic Muted or Issue).

---

# 3. Permissions, Privacy & Error Recovery
- Include exact `Info.plist` entries (`NSMicrophoneUsageDescription`, `NSSpeechRecognitionUsageDescription`) and minimal App Sandbox entitlements (`com.apple.security.device.audio-input`). Explicitly omit network client entitlements (`com.apple.security.network.client = false`) to enforce offline-only behavior at the OS level.
- Build a clean first-launch **Permissions & Diagnostics Checklist** that verifies Microphone permission, Speech Recognition permission, and On-Device Recognition availability, offering direct deep-links to macOS System Settings (`x-apple.systempreferences:...`) if anything is denied.
- Handle every failure mode gracefully without modal alerts interrupting a live presentation: mic revoked mid-talk, silent mic, audio route switch, empty script, or low recognition confidence.

---

# 4. Deliverables & Engineering Standards
Structure the response and codebase cleanly:
1. **Architecture Overview & File Tree:** Modular MVVM structure separating `App/`, `Windowing/` (NotchPanel, ScreenGeometry), `Audio/` (AudioCaptureManager, OfflineSpeechEngine, VADDetector), `Alignment/` (ScriptTokenizer, ScriptAlignmentEngine, CueParser), `Models/` (ScriptStore, AppSettings), `Hotkeys/` (GlobalHotkeyManager), and `UI/` (NotchOverlayView, ScriptEditorView, SettingsView, OnboardingView).
2. **Complete Source Code:** Provide full, compilable Swift files for every module—no omissions or truncated functions.
3. **Comprehensive Unit Tests (`XCTest`):** Include an exhaustive test suite for `ScriptAlignmentEngine` and `ScriptTokenizer` covering: normal reading, stuttering/word repetition, filler words ("um", "like"), skipping a sentence, ad-libbing and returning to script, spoken numbers/currencies, non-spoken `[CUE]` tags, stop-word anti-jump protection, and simulated 60-second recognition rollover continuity.
4. **Xcode Setup & Build Verification Guide:** Exact steps to create the Xcode project, configure entitlements/Info.plist, verify offline-only operation with Wi-Fi disabled, and test stealth mode in screen sharing.
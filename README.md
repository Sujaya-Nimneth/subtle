<p align="center"><img src="assets/icon.svg" width="96" height="96" alt="Subtle icon"></p>

<h1 align="center">Subtle</h1>

<p align="center">An offline teleprompter that follows your voice from your MacBook notch.</p>

Subtle keeps your script close to the camera while you present. It lives in the
menu bar and uses a compact top-center overlay on displays without a notch.
Choose a display in Settings and keep your slides or browser in focus.

## Present a script

Open the script library from the menu bar to write, paste or import text and
Markdown. You can also choose **Paste & Present** directly from the clipboard.
The editor saves locally and estimates your speaking time.

- **Voice Sync** follows your words, including repeats and skipped phrases.
  Stage directions such as `[PAUSE]`, Markdown headings and line comments stay
  visible without counting as speech.
- **VAD Pace** scrolls at your chosen speed while the microphone hears speech.
- **Fixed WPM** scrolls continuously without a microphone.
- **Manual** lets you control the reading position yourself.

Use ⌥⇧T to show or hide the overlay and ⌥⇧Space to start or pause. Customize
all six shortcuts in Settings → Shortcuts. The overlay also supports mirrored
text, click-through controls and an adjustable reading line.

## Privacy

Speech recognition runs on this Mac. Subtle has no accounts, analytics or
third-party runtime dependencies. The standard sandboxed build disables
outgoing network connections. It processes microphone audio in memory and
keeps scripts in Application Support and preferences in UserDefaults.

Screen-share stealth is on by default. **Check the actual shared view before
presenting sensitive text.** Capture behavior depends on the sharing tool
and capture mode. See the [verification checklist](docs/BUILD_AND_VERIFY.md).

## Build and run

Use macOS 14 or later on Apple Silicon or Intel, Swift 6 Command Line Tools
or Xcode 16+, and Python 3 for repository checks. Run from the checkout root.

```sh
Scripts/test.sh                     # Repository, debug build and behavioral checks
Scripts/run-app.sh debug            # Build and open the signed app
Scripts/build-app.sh release        # Assemble build/Subtle.app
Scripts/check-dead-code.sh          # Optional pinned Periphery scan
```

Launch the app bundle for microphone and speech permissions. The raw SwiftPM
executable lacks the bundle's privacy descriptions. The first dead-code scan
downloads its checksum-verified tool into the ignored build directory.

For Xcode, open `Subtle.xcodeproj` and select the **Subtle** scheme. Regenerate
with `xcodegen generate` after changing the project settings or app/test source
membership. Full Xcode enables XCTest in addition to the standalone checks.

## Engineering guides

- [Build and verify](docs/BUILD_AND_VERIFY.md) covers signing, universal builds,
  launch flags and [live regression runs](docs/BUILD_AND_VERIFY.md#live-regression-runs)
  for device changes, offline speech, full-screen slides and screen sharing.
- [Architecture](docs/ARCHITECTURE.md) explains the presentation pipeline,
  concurrency boundaries and design decisions.

## License

MIT — see [LICENSE](LICENSE).

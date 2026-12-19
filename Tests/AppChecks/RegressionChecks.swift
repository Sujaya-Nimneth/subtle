import AppKit
import SubtleCore

private final class FullVolume: FileManager, @unchecked Sendable {
    override func createDirectory(at url: URL, withIntermediateDirectories createIntermediates: Bool,
                                  attributes: [FileAttributeKey: Any]? = nil) throws {
        throw CocoaError(.fileWriteOutOfSpace)
    }
}

extension AppChecks {
    static func editingFailures(_ directory: URL) async throws {
        let files = FileManager.default
        let file = directory.appendingPathComponent("active.json")
        let original = directory.appendingPathComponent("saved.json")
        let store = ScriptStore(fileURL: file)
        let id = store.createScript(title: "Original", body: "Last good save").id
        store.saveNow()
        let bytes = try Data(contentsOf: file)
        let editor = ScriptEditorModel(store: store)
        editor.loadDraft()
        editor.draftBody = "First unsaved edit"
        editor.scheduleSave()

        // A nonempty directory blocks the atomic rename even when tests run as root.
        try files.moveItem(at: file, to: original)
        try files.createDirectory(at: file, withIntermediateDirectories: false)
        let marker = file.appendingPathComponent("keep")
        try bytes.write(to: marker)
        for _ in 0..<100 where store.lastError == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        precondition(store.lastError != nil && store.selectedScript?.body == editor.draftBody,
                     "autosave must surface a failed write and retain the draft")
        editor.draftTitle = "Revised"
        editor.draftBody = "Latest edit during outage"
        editor.scheduleSave()
        NotificationCenter.default.post(name: .flushScriptEditorDraft, object: nil)
        store.saveNow()
        precondition(store.lastError != nil && store.selectedScriptID == id)
        let untouched = try Data(contentsOf: marker)
        let saved = try Data(contentsOf: original)
        precondition(untouched == bytes && saved == bytes)
        try files.removeItem(at: file)
        try files.moveItem(at: original, to: file)
        store.saveNow()
        let reopened = ScriptStore(fileURL: file)
        precondition(store.lastError == nil && reopened.lastError == nil)
        precondition(reopened.selectedScriptID == id && reopened.selectedScript?.title == editor.draftTitle)
        precondition(reopened.selectedScript?.body == "Latest edit during outage")
        // Also fail before writing, with the last successful save still at its real path.
        let beforeFailure = try Data(contentsOf: file)
        let full = ScriptStore(fileURL: file, fileManager: FullVolume())
        let draft = ScriptEditorModel(store: full)
        draft.loadDraft()
        draft.draftBody = "Pending while disk is full"
        draft.saveNow()
        full.saveNow()
        let afterFailure = try Data(contentsOf: file)
        precondition(full.lastError != nil && beforeFailure == afterFailure)
        precondition(full.selectedScriptID == id && full.selectedScript?.body == draft.draftBody)
        print("PASS editor autosave failure, flush, recovery and out-of-space protection")
    }

    static func microphoneChanges(_ directory: URL) async {
        var starts = 0
        var missing = false
        let capture = AudioCaptureManager(input: .init(authorize: { true }, start: {
            starts += 1
            if missing { throw AudioCaptureError.noInputDevice }
        }))
        let recognizer = Recognizer()
        let engine = OfflineSpeechEngine(capture: capture, makeRecognizer: { _ in recognizer }, authorize: { true })
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ScriptStore(fileURL: directory.appendingPathComponent("swaps.json"))
        let words = "amber forest silver ocean winter garden purple lantern gentle river summer daylight"
        store.createScript(title: "Routes", body: words + " finish")
        let app = AppState(settingsStore: AppSettingsStore(defaults: defaults), scriptStore: store, speechEngine: engine)
        app.overlayController = NotchWindowController(settings: .default, orderFront: { _ in })
        app.hotkeys.suspend()
        app.wireSpeech()
        app.applySettings(.default, initial: true)
        app.handleLibraryChange(store.library)
        defer { app.shutdown() }

        app.startPresentation()
        await app.startTask?.value
        let tokens = words.split(separator: " ")
        for index in tokens.indices {
            recognizer.callbacks[0](tokens.prefix(index + 1).joined(separator: " "), false, nil)
            for _ in 0..<100 where app.cursorIndex != index + 1 { await Task.yield() }
            precondition(app.cursorIndex == index + 1)
            capture.applyAudioLevel(1)
            capture.setPreferredInputDevice(uid: index.isMultiple(of: 2) ? "usb" : nil)
            capture.handleConfigurationChange()
            capture.handleConfigurationChange()
            await capture.restartTask?.value
            precondition(starts == index + 2 && capture.isRunning && engine.status == .listening)
            precondition(!capture.isSpeaking && capture.level == 0, "replacement inherited old audio")
            precondition(app.isPresenting && app.activity.isActive && app.cursorIndex == index + 1)
        }
        capture.handleConfigurationChange()
        app.pausePresentation()
        await capture.restartTask?.value
        precondition(starts == tokens.count + 1 && !capture.isRunning)
        for mode in [PresentationMode.voiceSync, .vadPace] {
            var settings = app.settings
            settings.mode = mode
            app.applySettings(settings, initial: false)
            app.startPresentation()
            await app.startTask?.value
            precondition(capture.isRunning)
            missing = true
            capture.handleConfigurationChange()
            await capture.restartTask?.value
            for _ in 0..<100 where app.isPresenting { await Task.yield() }
            precondition(!app.isPresenting && !capture.isRunning && !app.activity.isActive)
            precondition(app.statusKind == .error && app.cursorIndex == tokens.count)
            missing = false
        }
        var fallback = app.settings
        fallback.mode = .manual
        app.applySettings(fallback, initial: false)
        app.startPresentation()
        await app.startTask?.value
        precondition(app.isPresenting && !capture.isRunning && app.cursorIndex == tokens.count)
        print("PASS repeated input replacement, interrupted restart, voice/VAD failure and manual fallback")
    }

    static func longSpeech() async {
        let recognizer = Recognizer()
        var now = 0.0
        let capture = AudioCaptureManager(input: .init(authorize: { true }, start: {}), now: { now })
        let engine = OfflineSpeechEngine(capture: capture, makeRecognizer: { _ in recognizer },
                                         authorize: { true }, now: { now }, sleep: { _ in })
        engine.apply(settings: .default)
        let words = ["amber", "river", "forest", "gentle", "rain", "bright", "lantern", "silver", "moon"]
        let cycles = 80
        let script = (0..<(cycles * 3 + 2)).map { words[$0 % words.count] }
        let alignment = ScriptAlignmentEngine(script: ScriptTokenizer().tokenize(script.joined(separator: " ")))
        engine.transcriptHandler = { transcript in
            let previous = alignment.cursorIndex
            alignment.feedTranscript(transcript)
            precondition(alignment.cursorIndex >= previous && alignment.state != .holding)
        }
        await engine.start()
        recognizer.callbacks[0](script[0], false, nil)
        for index in 0..<cycles {
            let start = 3 * index
            let current = script[max(0, start - 1)...(start + 1)].joined(separator: " ")
            recognizer.callbacks[index](current, false, nil)
            now += 46
            engine.checkRollover()
            precondition(recognizer.callbacks.count == index + 2)
            // Alternate a duplicated boundary with a word heard only by the retiring request.
            let next = start + (index.isMultiple(of: 2) ? 2 : 3)
            recognizer.callbacks[index + 1](script[next...(start + 3)].joined(separator: " "), false, nil)
            recognizer.callbacks[index](current + " " + script[start + 2], true, nil)
            await engine.handoffTask?.value
            recognizer.callbacks[index]("stale text", true, CocoaError(.fileReadUnknown))
            precondition(engine.transcript == script.prefix(start + 4).joined(separator: " "))
            precondition(alignment.cursorIndex == start + 4 && engine.status == .listening)
            precondition(capture.isRunning && recognizer.cancelled.count == index + 1)
        }
        // A live result during backoff invalidates the scheduled retry.
        recognizer.callbacks.last?(nil, false, CocoaError(.fileReadUnknown))
        recognizer.callbacks.last?(script.suffix(3).joined(separator: " "), false, nil)
        await engine.restartTask?.value
        precondition(recognizer.callbacks.count == cycles + 1 && engine.status == .listening,
                     "a stale retry replaced a healthy session")
        // Multiple finals can arrive inside one overlap. No superseded request may survive stop.
        for word in ["early", "late", "final"] { recognizer.callbacks.last?(word, true, nil) }
        engine.stop()
        await engine.handoffTask?.value
        precondition(recognizer.cancelled == Set(recognizer.callbacks.indices), "leaked retiring speech request")
        precondition(!capture.isRunning && engine.status == .stopped)
        print("PASS 80 offline rollovers (3,680 simulated seconds), overlap and rapid shutdown")
    }

    static func displayChanges() {
        var settings = AppSettings.default
        settings.clickThrough = true
        let window = NotchWindowController(settings: settings, orderFront: { _ in })
        let displays = NSScreen.screens.map(ScreenGeometry.displayID)
        precondition(!displays.isEmpty)
        let key = NSApp.keyWindow
        window.isPinned = true
        window.show(expanded: true, animated: true)
        for target in displays + [UInt32.max] + displays.reversed() {
            settings.targetDisplayID = target
            for stealth in [false, true] {
                settings.stealthMode = stealth
                window.apply(settings: settings)
                let screen = ScreenGeometry.preferredScreen(targetDisplayID: target)!
                let layout = window.layout!
                precondition(window.isExpanded && window.isPinned && window.isVisible)
                precondition(abs(window.panel.frame.midX - screen.frame.midX) <= 1)
                precondition(abs(window.panel.frame.maxY - screen.frame.maxY) <= 1)
                precondition(window.hoverPanel.frame == layout.hoverStripFrame)
                for panel in [window.panel, window.hoverPanel] as [NSPanel] {
                    precondition(panel.sharingType == (stealth ? .none : .readOnly))
                    precondition(!panel.isKeyWindow && !panel.isMainWindow)
                }
                precondition(NSApp.keyWindow === key)
            }
        }
        window.hide()
        typealias Result = LiveChecks.SharingResult
        for windowOnly in [true, false] {
            precondition(Result.evaluate(visible: [true, true, false], windowOnly: windowOnly) == .exposed)
            precondition(Result.evaluate(visible: [false, true, true], windowOnly: windowOnly) == .exposed)
            precondition(Result.evaluate(visible: [false, true, false], windowOnly: windowOnly) == .hidden)
            precondition(Result.evaluate(visible: [false, true], windowOnly: windowOnly) == .inconclusive)
            precondition(Result.evaluate(visible: [false, false, false], windowOnly: windowOnly)
                         == (windowOnly ? .isolatedWindow : .inconclusive))
        }
        print("PASS overlay placement, display fallback, sharing policy and remote observation scoring")
    }
}

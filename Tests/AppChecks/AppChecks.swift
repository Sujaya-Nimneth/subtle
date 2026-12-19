import AppKit
import AVFoundation
import Speech
import SubtleCore

final class Recognizer: SpeechRecognizer {
    var supportsOnDeviceRecognition = true
    var isAvailable = true
    var callbacks: [@MainActor (String?, Bool, Error?) -> Void] = []
    var cancelled = Set<Int>()

    func listen(_ request: SFSpeechAudioBufferRecognitionRequest,
                receive: @escaping @MainActor (String?, Bool, Error?) -> Void) -> () -> Void {
        precondition(request.requiresOnDeviceRecognition && request.shouldReportPartialResults)
        let id = callbacks.count
        callbacks.append(receive)
        return { self.cancelled.insert(id) }
    }
}

private final class NoBackup: FileManager, @unchecked Sendable {
    override func copyItem(at srcURL: URL, to dstURL: URL) throws {
        throw CocoaError(.fileWriteNoPermission)
    }
}

@main @MainActor
struct AppChecks {
    static func main() async throws {
        _ = NSApplication.shared
        if CommandLine.arguments.dropFirst().first == "live" {
            LiveChecks.launch(Array(CommandLine.arguments.dropFirst(2)))
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try persistence(directory)
        try await editingFailures(directory)
        try await audio()
        await speech()
        await microphoneChanges(directory)
        await longSpeech()
        overlay()
        displayChanges()
        await presentation(directory)
        print("PASS app integration checks")
    }

    static func persistence(_ directory: URL) throws {
        let file = directory.appendingPathComponent("corrupt.json")
        let original = Data("broken".utf8)
        try original.write(to: file)
        let broken = ScriptStore(fileURL: file, fileManager: NoBackup())
        broken.saveNow()
        let bytes = try Data(contentsOf: file)
        precondition(broken.lastError != nil && bytes == original)

        let store = ScriptStore(fileURL: directory.appendingPathComponent("editor.json"))
        let editor = ScriptEditorModel(store: store)
        editor.loadDraft()
        editor.draftBody = "unsaved text"
        editor.scheduleSave()
        NotificationCenter.default.post(name: .flushScriptEditorDraft, object: nil)
        store.saveNow()
        precondition(ScriptLibrary.load(from: store.storageURL).selectedScript?.body == "unsaved text")
        let source = directory.appendingPathComponent("import.md")
        var releases = 0
        do {
            _ = try editor.importScript(from: source, begin: { _ in true }, end: { _ in releases += 1 })
            preconditionFailure("missing file imported")
        } catch ScriptLibraryError.unreadableFile { }
        precondition(releases == 1)
        try "new script".write(to: source, atomically: true, encoding: .utf8)
        let imported = try editor.importScript(from: source, begin: { _ in true }, end: { _ in releases += 1 })
        precondition(releases == 2 && store.selectedScriptID == imported.id)
        _ = try editor.importScript(from: source, begin: { _ in false }, end: { _ in releases += 1 })
        precondition(releases == 2)
    }

    static func audio() async throws {
        precondition(!AudioCaptureManager.validFormat(rate: 0, channels: 1))
        precondition(!AudioCaptureManager.validFormat(rate: 48000, channels: 0))
        precondition(AudioCaptureManager.validFormat(rate: 44100, channels: 2))
        let input = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
        let format = try AudioCaptureManager.captureFormat(output: AVAudioFormat(), fallback: input)
        precondition(format == input)
        var time: Double = 0
        var starts = 0
        var failed = false
        let capture = AudioCaptureManager(input: .init(authorize: { true }, start: {
            starts += 1
            if starts == 3 { throw AudioCaptureError.noInputDevice }
        }), now: { time })
        try await capture.start()
        time = 6
        capture.applyAudioLevel(0)
        precondition(!capture.isMicSilent)
        time += 0.1
        capture.applyAudioLevel(0)
        precondition(capture.isMicSilent)
        time += 0.1
        capture.applyAudioLevel(1)
        precondition(!capture.isMicSilent && capture.isSpeaking && capture.level > 0)
        capture.handleConfigurationChange()
        capture.handleConfigurationChange()
        await capture.restartTask?.value
        precondition(starts == 2 && capture.isRunning)
        capture.failureHandler = { _ in failed = true }
        capture.handleConfigurationChange()
        await capture.restartTask?.value
        precondition(failed && !capture.isRunning)
        let denied = AudioCaptureManager(input: .init(authorize: { false }, start: { starts += 1 }))
        do {
            try await denied.start()
            preconditionFailure("denied microphone started")
        } catch AudioCaptureError.permissionDenied { }
        var pending: CheckedContinuation<Bool, Never>?
        let delayed = AudioCaptureManager(input: .init(authorize: {
            await withCheckedContinuation { pending = $0 }
        }, start: { starts += 1 }))
        let task = Task { try await delayed.start() }
        for _ in 0..<100 where pending == nil { await Task.yield() }
        precondition(pending != nil)
        delayed.stop()
        pending?.resume(returning: true)
        do {
            try await task.value
            preconditionFailure("late capture resurrected")
        } catch is CancellationError { }
        precondition(!delayed.isRunning && starts == 3)
    }

    static func speech() async {
        let recognizer = Recognizer()
        var time: Double = 0
        var waits: [UInt64] = []
        var authorized = false
        let capture = AudioCaptureManager(input: .init(authorize: { true }, start: {}), now: { time })
        let engine = OfflineSpeechEngine(capture: capture, makeRecognizer: { _ in recognizer },
                                         authorize: { authorized }, now: { time }, sleep: { waits.append($0) })
        engine.apply(settings: .default)
        await engine.start()
        precondition(engine.status == .permissionDenied)
        authorized = true
        recognizer.supportsOnDeviceRecognition = false
        await engine.start()
        precondition(recognizer.callbacks.isEmpty && !capture.isRunning)
        recognizer.supportsOnDeviceRecognition = true
        await engine.start()
        precondition(engine.status.isListening && capture.isRunning)
        recognizer.callbacks[0]("one two", false, nil)
        capture.applyAudioLevel(0)
        time = 35.9
        capture.applyAudioLevel(0)
        engine.checkRollover()
        precondition(recognizer.callbacks.count == 1)
        time = 36
        engine.checkRollover()
        precondition(recognizer.callbacks.count == 2 && recognizer.cancelled.isEmpty)
        recognizer.callbacks[1]("three four", false, nil)
        recognizer.callbacks[0]("one two three", true, nil)
        await engine.handoffTask?.value
        precondition(waits == [400_000_000] && recognizer.cancelled == [0])
        recognizer.callbacks[0]("stale", true, nil)
        precondition(engine.transcript == "one two three four")
        time += 46
        capture.applyAudioLevel(1)
        engine.checkRollover()
        await engine.handoffTask?.value
        precondition(recognizer.callbacks.count == 3)
        for delay: UInt64 in [500_000_000, 1_000_000_000, 2_000_000_000, 4_000_000_000, 4_000_000_000] {
            recognizer.callbacks.last?(nil, false, CocoaError(.fileReadUnknown))
            await engine.restartTask?.value
            await engine.handoffTask?.value
            precondition(waits.suffix(2) == [delay, 400_000_000])
        }
        recognizer.callbacks.last?(nil, false, CocoaError(.fileReadUnknown))
        guard case .error = engine.status else { preconditionFailure("retry limit") }
        precondition(!capture.isRunning)
    }

    static func overlay() {
        let screens = [ScreenSnapshot(id: 1, name: "External", hasNotch: false),
                       ScreenSnapshot(id: 2, name: "Built-in", hasNotch: true)]
        precondition(ScreenGeometry.preferredID(in: screens, target: 1, main: 2) == 1)
        precondition(ScreenGeometry.preferredID(in: screens, target: 3, main: 1) == 2)
        precondition(ScreenGeometry.preferredID(in: [], target: nil, main: nil) == nil)
        var settings = AppSettings.default
        let window = NotchWindowController(settings: settings, orderFront: { _ in })
        for panel in [window.panel, window.hoverPanel] as [NSPanel] {
            precondition(!panel.canBecomeKey && !panel.canBecomeMain && !panel.hidesOnDeactivate)
            precondition(panel.styleMask.contains(.nonactivatingPanel) && panel.sharingType == .none)
            precondition(panel.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary,
                                                                   .stationary, .ignoresCycle]))
            precondition(panel.level.rawValue > Int(CGWindowLevelForKey(.mainMenuWindow)))
        }
        settings.stealthMode = false
        settings.clickThrough = true
        window.apply(settings: settings)
        window.show(expanded: false, animated: false)
        precondition(window.panel.sharingType == .readOnly && window.hoverPanel.sharingType == .readOnly)
        precondition(window.panel.ignoresMouseEvents && !window.controlsRevealed)
        window.handlePointerEntered()
        precondition(window.controlsRevealed && !window.panel.ignoresMouseEvents && window.isExpanded)
        window.hide()
        precondition(!window.isVisible && !window.isPinned)
        let focal = ScriptTextView.focalOffset(height: 300, fraction: 0.4)
        let height = ScriptTextView.contentHeight(textHeight: 700, viewport: 300, fraction: 0.4)
        precondition(focal == 120 && height - 300 >= 700 - focal)
    }

    static func presentation(_ directory: URL) async {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettingsStore(defaults: defaults)
        let store = ScriptStore(fileURL: directory.appendingPathComponent("presentation.json"))
        let capture = AudioCaptureManager(input: .init(authorize: { true }, start: {}))
        let recognizer = Recognizer()
        let engine = OfflineSpeechEngine(capture: capture, makeRecognizer: { _ in recognizer }, authorize: { true })
        let app = AppState(settingsStore: settings, scriptStore: store, speechEngine: engine)
        app.overlayController = NotchWindowController(settings: .default, orderFront: { _ in })
        app.hotkeys.suspend()
        app.wireHotkeys()
        app.applySettings(.default, initial: true)
        app.hotkeys.onRegistrationErrors?([(.reset, -123)])
        for _ in 0..<100 where app.hotkeyWarning == nil { await Task.yield() }
        precondition(app.hotkeyWarning?.contains("-123") == true)
        var config = AppSettings.default
        var chord = HotkeyAction.reset.defaultHotkey
        chord.displayKey = "Different label"
        config.setHotkey(chord, for: .toggleOverlay)
        precondition(AppState.duplicateHotkeyWarning(for: config) != nil)
        precondition(!HotkeyRecorderModel.accepts([.shift]) && HotkeyRecorderModel.accepts([.control]))
        config.hotkeys = HotkeyAction.defaultBindings
        precondition(AppState.duplicateHotkeyWarning(for: config) == nil)
        app.handleLibraryChange(ScriptLibrary())
        precondition(!app.canPresent)
        app.handleLibraryChange(store.library)
        app.startPresentation()
        await app.startTask?.value
        precondition(app.activity.isActive && engine.status.isListening && capture.isRunning)
        app.nudge(by: 1)
        app.handleWake()
        await app.startTask?.value
        config.speechLocaleIdentifier = "en-GB"
        app.applySettings(config, initial: false)
        await app.startTask?.value
        precondition(app.cursorIndex == 1 && recognizer.callbacks.count == 3)
        for mode in [PresentationMode.vadPace, .fixedWPM, .manual] {
            config.mode = mode
            app.applySettings(config, initial: false)
            await app.startTask?.value
            precondition(capture.isRunning == (mode == .vadPace) && app.isPresenting)
        }
        app.pausePresentation()
        precondition(!app.activity.isActive && !capture.isRunning)
        app.startPresentation()
        app.nudge(by: 1000)
        precondition(!app.activity.isActive && !app.isPresenting)
        app.startPresentation()
        app.handleSpeechStatus(.error("test failure"))
        precondition(!app.activity.isActive && app.statusKind == .error)
        app.startPresentation()
        app.hideOverlay()
        precondition(!app.activity.isActive && !app.overlayController.isVisible)
        app.startPresentation()
        store.updateScript(id: store.selectedScriptID!, body: "edited")
        app.handleLibraryChange(store.library)
        precondition(!app.activity.isActive && !app.isPresenting)
        app.shutdown()
    }
}

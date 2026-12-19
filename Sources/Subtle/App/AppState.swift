import AppKit
import Combine
import Foundation
import SubtleCore
import SwiftUI

enum PresentationStatusKind: Equatable {
    case idle
    case active
    case holding
    case complete
    case error
}

/// Central coordinator for the teleprompter.
///
/// Owns the stores, speech pipeline, alignment engine, overlay window, global
/// hotkeys, and presentation activity. SwiftUI views observe this object; the
/// alignment and persistence logic stay in `SubtleCore`.
@MainActor
final class AppState: ObservableObject {

    static let shared = AppState()

    let settingsStore: AppSettingsStore
    let scriptStore: ScriptStore
    let speechEngine: OfflineSpeechEngine
    let permissions: PermissionsManager
    let windowManager: WindowManager

    private(set) lazy var hotkeys = GlobalHotkeyManager()
    lazy var overlayController = NotchWindowController(settings: settingsStore.settings)

    @Published private(set) var settings: AppSettings
    @Published private(set) var tokenizedScript: TokenizedScript?
    @Published private(set) var currentScript: Script?
    @Published private(set) var cursorIndex: Int = 0
    @Published private(set) var alignmentState: AlignmentState = .idle
    @Published private(set) var progress: Double = 0
    @Published private(set) var isPresenting = false
    @Published private(set) var statusMessage = "Ready"
    @Published private(set) var isMicSilent = false
    @Published private(set) var isOverlayVisible = false
    @Published private(set) var isOverlayExpanded = false
    @Published private(set) var availableInputDevices: [AudioInputDevice] = []
    @Published private(set) var hotkeyWarning: String?

    private var alignmentEngine: ScriptAlignmentEngine?
    let activity = PresentationActivity()
    /// Lightweight CoreAudio listener that keeps device menus current without
    /// opening the microphone.
    private let deviceObserver = AudioDeviceObserver()
    private var timedAdvanceTask: Task<Void, Never>?
    /// The in-flight mode startup. Cancelled whenever presentation stops,
    /// restarts, finishes, fails, or the app shuts down so a slow permission
    /// prompt cannot resurrect audio after the user paused.
    private(set) var startTask: Task<Void, Never>?
    /// Distinguishes a cancelled startup from a newer one so a late-returning
    /// old task never tears down audio that its replacement just started.
    private var startGeneration = 0
    private var autoAdvance = AutoAdvanceAccumulator()
    private var lastTickTime: TimeInterval = 0
    private var cancellables: Set<AnyCancellable> = []
    private var didStart = false
    private var lastLoadedScriptID: UUID?
    private var lastLoadedBody: String?
    private var lastErrorMessage: String?
    private var lastRegisteredHotkeys: [String: Hotkey]?
    private var hotkeyRegistrationFailures: [(HotkeyAction, OSStatus)] = []
    private var duplicateHotkeyWarning: String?
    private var wakeObserver: NSObjectProtocol?
    private var activationObserver: NSObjectProtocol?

    private convenience init() {
        self.init(settingsStore: AppSettingsStore(), scriptStore: ScriptStore())
    }

    init(settingsStore: AppSettingsStore, scriptStore: ScriptStore, speechEngine: OfflineSpeechEngine? = nil) {

        self.settingsStore = settingsStore
        self.scriptStore = scriptStore
        self.settings = settingsStore.settings
        self.speechEngine = speechEngine ?? OfflineSpeechEngine(
            localeIdentifier: settingsStore.settings.speechLocaleIdentifier
        )
        self.permissions = PermissionsManager(
            localeIdentifier: settingsStore.settings.speechLocaleIdentifier
        )
        self.windowManager = WindowManager()
    }

    // MARK: - Lifecycle

    func start() {
        guard !didStart else { return }
        didStart = true

        overlayController.setRootView(
            AnyView(NotchOverlayView(appState: self, controller: overlayController))
        )
        overlayController.$isVisible
            .sink { [weak self] visible in
                Task { @MainActor in
                    self?.isOverlayVisible = visible
                }
            }
            .store(in: &cancellables)

        overlayController.$isExpanded
            .sink { [weak self] expanded in
                Task { @MainActor in
                    self?.isOverlayExpanded = expanded
                }
            }
            .store(in: &cancellables)

        deviceObserver.onChange = { [weak self] in
            Task { @MainActor in
                self?.refreshAudioDevices()
            }
        }
        deviceObserver.start()

        wireHotkeys()
        wireSpeech()
        wireStores()
        observeWake()

        permissions.refresh()
        refreshAudioDevices()
        applySettings(settingsStore.settings, initial: true)
        loadSelectedScript(resetCursor: true)
        overlayController.show(expanded: false, animated: false)

        let arguments = CommandLine.arguments
        let skipOnboarding = arguments.contains("--skip-onboarding")

        if !settingsStore.settings.hasCompletedOnboarding, !skipOnboarding {
            windowManager.showOnboarding(appState: self)
        }
        if arguments.contains("--open-editor") {
            windowManager.showEditor(appState: self)
        }
        if arguments.contains("--open-settings") {
            windowManager.showSettings(appState: self)
        }
        if arguments.contains("--show-overlay") {
            overlayController.isPinned = true
            overlayController.show(expanded: true)
        }
    }

    func shutdown() {
        cancelStartTask()
        pausePresentation()
        stopTimedAdvance()
        hotkeys.unregisterAll()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
        deviceObserver.stop()
        // Flush the editor draft synchronously before the stores persist.
        NotificationCenter.default.post(name: .flushScriptEditorDraft, object: nil)
        saveNow()
    }

    func saveNow() {
        settingsStore.saveNow()
        scriptStore.saveNow()
    }

    // MARK: - Wiring

    func wireHotkeys() {
        hotkeys.onAction = { [weak self] action in
            Task { @MainActor in
                self?.performHotkey(action)
            }
        }
        hotkeys.onRegistrationErrors = { [weak self] failures in
            Task { @MainActor in
                self?.hotkeyRegistrationFailures = failures
                self?.updateHotkeyWarning()
            }
        }
    }

    private func updateHotkeyWarning() {
        var parts: [String] = []

        if let duplicateHotkeyWarning {
            parts.append(duplicateHotkeyWarning)
        }
        if !hotkeyRegistrationFailures.isEmpty {
            let names = hotkeyRegistrationFailures
                .map { "\($0.0.displayName) (OSStatus \($0.1))" }
                .joined(separator: ", ")
            parts.append("Could not register \(names).")
        }

        hotkeyWarning = parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// Two Subtle actions bound to the same chord would fight over one Carbon
    /// registration. Surface the conflict instead of silently losing a key.
    static func duplicateHotkeyWarning(for settings: AppSettings) -> String? {
        struct Chord: Hashable {
            let key: UInt32
            let modifiers: HotkeyModifiers
        }
        var seen: [Chord: HotkeyAction] = [:]
        for action in HotkeyAction.allCases {
            let hotkey = settings.hotkey(for: action)
            let chord = Chord(key: hotkey.keyCode, modifiers: hotkey.modifiers)
            if let existing = seen[chord] {
                return "\(action.displayName) and \(existing.displayName) both use \(hotkey.displayString)."
            }
            seen[chord] = action
        }
        return nil
    }

    private func wireSpeech() {
        speechEngine.transcriptHandler = { [weak self] transcript in
            Task { @MainActor in
                self?.handleTranscript(transcript)
            }
        }

        speechEngine.$status
            .sink { [weak self] status in
                Task { @MainActor in
                    self?.handleSpeechStatus(status)
                }
            }
            .store(in: &cancellables)

        speechEngine.capture.$isMicSilent
            .sink { [weak self] silent in
                Task { @MainActor in
                    guard let self else { return }
                    self.isMicSilent = silent
                    guard self.isPresenting else { return }

                    if silent {
                        self.statusMessage = "Microphone is silent"
                    } else if self.statusMessage == "Microphone is silent" {
                        // Speech resumed; restore the live status instead of
                        // leaving the silence warning pinned in the header.
                        self.statusMessage = self.alignmentState == .holding
                            ? "Ad-lib hold"
                            : "Listening"
                    }
                }
            }
            .store(in: &cancellables)
    }

    private func wireStores() {
        settingsStore.$settings
            .dropFirst()
            .sink { [weak self] newSettings in
                Task { @MainActor in
                    self?.applySettings(newSettings, initial: false)
                }
            }
            .store(in: &cancellables)

        scriptStore.$library
            .dropFirst()
            .debounce(for: .milliseconds(150), scheduler: RunLoop.main)
            .sink { [weak self] library in
                Task { @MainActor in
                    self?.handleLibraryChange(library)
                }
            }
            .store(in: &cancellables)
    }

    private func observeWake() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleWake()
            }
        }

        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.permissions.refresh()
            }
        }
    }

    // MARK: - Settings

    func applySettings(_ newSettings: AppSettings, initial: Bool) {
        let previous = settings
        settings = newSettings

        overlayController.apply(settings: newSettings)
        speechEngine.apply(settings: newSettings)
        speechEngine.capture.setVADSensitivity(newSettings.vadSensitivity)
        permissions.updateLocale(newSettings.speechLocaleIdentifier)
        alignmentEngine?.configuration.matchThreshold = newSettings.alignmentStrictness

        if initial || lastRegisteredHotkeys != newSettings.hotkeys {
            lastRegisteredHotkeys = newSettings.hotkeys
            hotkeyRegistrationFailures = []
            duplicateHotkeyWarning = Self.duplicateHotkeyWarning(for: newSettings)
            updateHotkeyWarning()
            hotkeys.register(bindings: newSettings.hotkeys)
        }

        guard !initial else { return }

        if previous.inputDeviceUID != newSettings.inputDeviceUID {
            refreshAudioDevices()
        }
        if isPresenting,
           previous.mode != newSettings.mode
            || previous.speechLocaleIdentifier != newSettings.speechLocaleIdentifier {
            // speechEngine.apply(settings:) has already stopped a running
            // engine and adopted the new locale; restart the active mode so
            // every mode picks the change up through one lifecycle.
            restartActiveMode()
        }
    }

    func handleWake() {
        permissions.refresh()
        if isPresenting {
            restartActiveMode()
        }
    }

    // MARK: - Presentation control

    var canPresent: Bool {
        currentScript?.isEmpty == false && tokenizedScript?.isEmpty == false
    }

    func startPresentation() {
        guard canPresent else {
            statusMessage = "Add a script to begin"
            windowManager.showEditor(appState: self)
            return
        }
        guard !isPresenting else { return }

        if alignmentEngine?.isFinished == true {
            resetToTop()
        }

        lastErrorMessage = nil
        isPresenting = true
        statusMessage = "Starting…"
        overlayController.isPinned = true
        overlayController.show(expanded: true, animated: true)
        activity.begin()
        autoAdvance.reset()
        lastTickTime = ProcessInfo.processInfo.systemUptime

        beginStartActiveAudio()
    }

    func pausePresentation() {
        cancelStartTask()
        guard isPresenting else { return }

        isPresenting = false
        stopTimedAdvance()
        speechEngine.stop()
        speechEngine.capture.stop()
        activity.end()
        overlayController.isPinned = false
        statusMessage = "Paused"
    }

    func togglePresentation() {
        if isPresenting {
            pausePresentation()
        } else {
            startPresentation()
        }
    }

    func resetToTop() {
        alignmentEngine?.reset()
        alignmentEngine?.synchronizeTranscript(speechEngine.transcript)
        autoAdvance.reset()
        syncCursorFromEngine()

        if isPresenting {
            statusMessage = settings.mode == .voiceSync ? "Listening" : "Reset"
        } else {
            statusMessage = "Ready"
        }
    }

    func nudge(by delta: Int) {
        alignmentEngine?.nudge(by: delta)
        syncCursorFromEngine()
        if isPresenting, alignmentEngine?.isFinished == true {
            finishPresentation()
        }
    }

    /// Moves the cursor to a word tapped in the overlay.
    func jumpToToken(at index: Int) {
        guard let engine = alignmentEngine else { return }
        engine.setCursor(to: index)
        syncCursorFromEngine()
        if isPresenting, engine.isFinished {
            finishPresentation()
        }
    }

    /// Mouse-wheel nudging applies while the user drives the scroll: Manual
    /// mode or a paused presentation.
    func handleScrollNudge(_ steps: Int) {
        guard steps != 0 else { return }
        guard !isPresenting || settings.mode == .manual else { return }
        nudge(by: steps)
    }

    func cycleMode() {
        let modes = PresentationMode.allCases
        guard let index = modes.firstIndex(of: settings.mode) else { return }
        let next = modes[(index + 1) % modes.count]
        settingsStore.settings.mode = next
        lastErrorMessage = nil
        statusMessage = next.displayName
    }

    func toggleOverlay() {
        if !overlayController.isVisible {
            showOverlay()
        } else if overlayController.isExpanded {
            hideOverlay()
        } else {
            // Launch leaves the panel visible but collapsed inside the notch.
            // The first hotkey press should reveal it, not hide it.
            overlayController.show(expanded: true, animated: true)
        }
    }

    func showOverlay() {
        overlayController.show(expanded: true, animated: true)
    }

    func hideOverlay() {
        pausePresentation()
        overlayController.hide()
        lastErrorMessage = nil
        statusMessage = "Ready"
    }

    func presentCurrentScript() {
        if let script = scriptStore.selectedScript,
           script.id != lastLoadedScriptID || script.body != lastLoadedBody {
            loadScript(script, resetCursor: true)
        }
        overlayController.show(expanded: true, animated: true)
        startPresentation()
    }

    func pasteAndPresent() {
        guard let text = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !text.isEmpty
        else {
            NSSound.beep()
            statusMessage = "Clipboard is empty"
            return
        }

        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        let script = scriptStore.createScript(
            title: "Pasted \(formatter.string(from: Date()))",
            body: text
        )
        scriptStore.select(script.id)
        loadScript(script, resetCursor: true)
        overlayController.show(expanded: true, animated: true)
        startPresentation()
    }

    // MARK: - Mode pipeline

    /// Starts the active mode on a cancellable task.
    private func beginStartActiveAudio() {
        cancelStartTask()
        startGeneration += 1
        let generation = startGeneration
        startTask = Task { [weak self] in
            await self?.startActiveAudio(generation: generation)
        }
    }

    private func cancelStartTask() {
        startTask?.cancel()
        startTask = nil
    }

    private func startActiveAudio(generation: Int) async {
        stopTimedAdvance()
        guard !Task.isCancelled,
              generation == startGeneration,
              isPresenting
        else { return }
        let mode = settings.mode

        switch mode {
        case .voiceSync:
            // One recognition-session reset per voice-sync startup, including
            // restarts. startPresentation() no longer calls this separately.
            alignmentEngine?.beginNewRecognitionSession()
            await speechEngine.start()

            guard !Task.isCancelled,
                  generation == startGeneration,
                  isPresenting
            else {
                // Only undo our own late start; a newer startup owns the engine.
                if generation == startGeneration {
                    speechEngine.stop()
                }
                return
            }

            if speechEngine.status.isListening {
                statusMessage = "Listening"
            } else {
                handleSpeechStatus(speechEngine.status)
            }

        case .vadPace:
            speechEngine.stop()
            // VAD Pace owns the capture directly, so it must also observe
            // device failures; otherwise a disconnected microphone silently
            // freezes the scroll.
            speechEngine.capture.failureHandler = { [weak self] message in
                Task { @MainActor in
                    self?.handleCaptureFailure(message, generation: generation)
                }
            }
            do {
                try await speechEngine.capture.start()

                guard !Task.isCancelled,
                      generation == startGeneration,
                      isPresenting
                else {
                    if generation == startGeneration {
                        speechEngine.capture.failureHandler = nil
                        speechEngine.capture.stop()
                    }
                    return
                }

                statusMessage = "Listening"
                startTimedAdvance(useVAD: true)
            } catch {
                guard !Task.isCancelled,
                      generation == startGeneration,
                      isPresenting
                else { return }
                failPresentation(error.localizedDescription)
            }

        case .fixedWPM:
            speechEngine.stop()
            guard !Task.isCancelled,
                  generation == startGeneration,
                  isPresenting
            else { return }
            statusMessage = "Scrolling"
            startTimedAdvance(useVAD: false)

        case .manual:
            speechEngine.stop()
            guard !Task.isCancelled,
                  generation == startGeneration,
                  isPresenting
            else { return }
            statusMessage = "Manual"
        }
    }

    private func restartActiveMode() {
        cancelStartTask()
        guard isPresenting else { return }

        stopTimedAdvance()
        speechEngine.stop()
        speechEngine.capture.stop()
        autoAdvance.reset()
        lastTickTime = ProcessInfo.processInfo.systemUptime

        beginStartActiveAudio()
    }

    private func startTimedAdvance(useVAD: Bool) {
        timedAdvanceTask?.cancel()
        autoAdvance.reset()
        lastTickTime = ProcessInfo.processInfo.systemUptime

        timedAdvanceTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 50_000_000)
                guard !Task.isCancelled, let self, self.isPresenting else { return }
                self.tickAutoAdvance(useVAD: useVAD)
            }
        }
    }

    private func tickAutoAdvance(useVAD: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        let delta = min(max(now - lastTickTime, 0), 0.25)
        lastTickTime = now

        let isActive = useVAD ? speechEngine.capture.isSpeaking : true
        let words = autoAdvance.advance(
            deltaTime: delta,
            wordsPerMinute: settings.wordsPerMinute,
            isActive: isActive
        )
        guard words > 0, let engine = alignmentEngine else { return }

        engine.nudge(by: words)
        syncCursorFromEngine()

        if engine.isFinished {
            finishPresentation()
        }
    }

    private func stopTimedAdvance() {
        timedAdvanceTask?.cancel()
        timedAdvanceTask = nil
    }

    private func finishPresentation() {
        cancelStartTask()
        guard isPresenting else { return }

        isPresenting = false
        stopTimedAdvance()
        speechEngine.stop()
        speechEngine.capture.stop()
        activity.end()
        overlayController.isPinned = false
        statusMessage = "Complete"
    }

    private func handleCaptureFailure(_ message: String, generation: Int) {
        guard generation == startGeneration, isPresenting else { return }
        failPresentation(message)
    }

    private func failPresentation(_ message: String) {
        cancelStartTask()
        lastErrorMessage = message
        isPresenting = false
        stopTimedAdvance()
        speechEngine.stop()
        speechEngine.capture.stop()
        activity.end()
        overlayController.isPinned = false
        statusMessage = message
    }

    // MARK: - Speech handling

    private func handleTranscript(_ transcript: String) {
        guard isPresenting, settings.mode == .voiceSync, let engine = alignmentEngine else {
            return
        }

        let update = engine.feedTranscript(transcript)
        cursorIndex = update.cursorIndex
        alignmentState = update.state
        progress = engine.progress

        switch update.state {
        case .finished:
            statusMessage = "Complete"
            finishPresentation()
        case .holding:
            statusMessage = "Ad-lib hold"
        case .listening:
            if isPresenting {
                statusMessage = "Listening"
            }
        case .idle:
            break
        }
    }

    func handleSpeechStatus(_ status: SpeechEngineStatus) {
        switch status {
        case .listening, .rollingOver:
            lastErrorMessage = nil
            if isPresenting {
                statusMessage = alignmentState == .holding ? "Ad-lib hold" : "Listening"
            }

        case .recovering:
            if isPresenting {
                statusMessage = "Reconnecting…"
            }

        case .permissionDenied:
            let message = "Speech recognition permission was denied. Enable it in System Settings."
            lastErrorMessage = message
            statusMessage = message
            if isPresenting {
                failPresentation(message)
            }

        case .unavailable(let message), .error(let message):
            lastErrorMessage = message
            statusMessage = message
            if isPresenting {
                failPresentation(message)
            }

        case .requestingPermission, .starting:
            if isPresenting {
                statusMessage = "Starting…"
            }

        case .idle, .stopped:
            if !isPresenting,
               lastErrorMessage == nil,
               statusMessage != "Complete",
               statusMessage != "Paused" {
                statusMessage = "Ready"
            }
        }
    }

    // MARK: - Scripts

    private func loadSelectedScript(resetCursor: Bool) {
        guard let script = scriptStore.selectedScript else {
            currentScript = nil
            tokenizedScript = nil
            alignmentEngine = nil
            cursorIndex = 0
            progress = 0
            alignmentState = .idle
            return
        }
        loadScript(script, resetCursor: resetCursor)
    }

    private func loadScript(_ script: Script, resetCursor: Bool) {
        let tokenized = ScriptTokenizer().tokenize(script.body)
        let configuration = AlignmentConfiguration(matchThreshold: settings.alignmentStrictness)
        let engine = ScriptAlignmentEngine(script: tokenized, configuration: configuration)

        if !resetCursor, let previous = alignmentEngine {
            engine.setCursor(to: min(previous.cursorIndex, tokenized.tokens.count))
        }

        alignmentEngine = engine
        tokenizedScript = tokenized
        currentScript = script
        lastLoadedScriptID = script.id
        lastLoadedBody = script.body
        syncCursorFromEngine()
    }

    private func syncCursorFromEngine() {
        guard let engine = alignmentEngine else {
            cursorIndex = 0
            progress = 0
            alignmentState = .idle
            return
        }
        cursorIndex = engine.cursorIndex
        progress = engine.progress
        alignmentState = engine.state
    }

    func handleLibraryChange(_ library: ScriptLibrary) {
        guard let selected = library.selectedScript else {
            if isPresenting {
                pausePresentation()
            }
            currentScript = nil
            tokenizedScript = nil
            alignmentEngine = nil
            cursorIndex = 0
            progress = 0
            alignmentState = .idle
            return
        }

        if selected.id != lastLoadedScriptID {
            if isPresenting {
                pausePresentation()
            }
            loadScript(selected, resetCursor: true)
        } else if selected.body != lastLoadedBody {
            if isPresenting {
                pausePresentation()
            }
            loadScript(selected, resetCursor: true)
        } else {
            currentScript = selected
        }
    }

    // MARK: - Hotkey actions

    private func performHotkey(_ action: HotkeyAction) {
        switch action {
        case .toggleOverlay:
            toggleOverlay()
        case .startPause:
            togglePresentation()
        case .reset:
            resetToTop()
        case .nudgeUp:
            nudge(by: -1)
        case .nudgeDown:
            nudge(by: 1)
        case .switchMode:
            cycleMode()
        }
    }

    // MARK: - Windows and devices

    func selectScript(_ id: UUID?) {
        if isPresenting {
            pausePresentation()
        }
        scriptStore.select(id)
        if let script = scriptStore.selectedScript {
            loadScript(script, resetCursor: true)
        } else {
            loadSelectedScript(resetCursor: true)
        }
    }

    func showEditor() {
        windowManager.showEditor(appState: self)
    }

    func showSettings() {
        windowManager.showSettings(appState: self)
    }

    func showOnboarding() {
        permissions.refresh()
        windowManager.showOnboarding(appState: self)
    }

    func completeOnboarding() {
        settingsStore.settings.hasCompletedOnboarding = true
        settingsStore.saveNow()
        windowManager.closeOnboarding()
        permissions.refresh()
        overlayController.show(expanded: true, animated: true)
    }

    func refreshAudioDevices() {
        availableInputDevices = AudioDeviceObserver.inputDevices()
    }

    func selectInputDevice(uid: String?) {
        settingsStore.settings.inputDeviceUID = uid
        speechEngine.capture.setPreferredInputDevice(uid: uid)
        refreshAudioDevices()
    }

    func showAbout() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
            ?? SubtleCore.version

        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Subtle",
            .applicationVersion: version,
            .credits: NSAttributedString(
                string: "A 100% offline teleprompter for the MacBook notch."
            )
        ])
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Derived state

    var hasScript: Bool {
        tokenizedScript?.isEmpty == false
    }

    var isError: Bool {
        lastErrorMessage != nil
    }

    var currentScriptTitle: String {
        currentScript?.displayTitle ?? "No script"
    }

    var statusKind: PresentationStatusKind {
        if lastErrorMessage != nil || (isMicSilent && isPresenting) {
            return .error
        }
        if isPresenting {
            switch alignmentState {
            case .holding: return .holding
            case .finished: return .complete
            default: return .active
            }
        }
        if statusMessage == "Complete" {
            return .complete
        }
        // A visible-but-collapsed notch is idle, not holding.
        return .idle
    }

    var menuBarSymbol: String {
        if lastErrorMessage != nil {
            return "exclamationmark.triangle"
        }
        return isPresenting ? "waveform" : "text.alignleft"
    }
}

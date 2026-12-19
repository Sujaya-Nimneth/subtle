import AVFoundation
import Combine
import Foundation
import Speech
import SubtleCore

protocol SpeechRecognizer {
    var supportsOnDeviceRecognition: Bool { get }
    var isAvailable: Bool { get }
    func listen(_ request: SFSpeechAudioBufferRecognitionRequest,
                receive: @escaping @MainActor (String?, Bool, Error?) -> Void) -> () -> Void
}

extension SFSpeechRecognizer: SpeechRecognizer {
    func listen(_ request: SFSpeechAudioBufferRecognitionRequest,
                receive: @escaping @MainActor (String?, Bool, Error?) -> Void) -> () -> Void {
        let task = recognitionTask(with: request) { result, error in
            Task { @MainActor in
                receive(result?.bestTranscription.formattedString, result?.isFinal ?? false, error)
            }
        }
        return { task.cancel() }
    }
}

enum SpeechEngineStatus: Equatable {
    case idle
    case requestingPermission
    case permissionDenied
    case unavailable(String)
    case starting
    case listening
    case rollingOver
    /// A transient recognition failure is being retried with backoff.
    case recovering(String)
    case stopped
    case error(String)

    var isListening: Bool {
        switch self {
        case .listening, .rollingOver, .recovering: return true
        default: return false
        }
    }

    var isRecovering: Bool {
        if case .recovering = self { return true }
        return false
    }

    var displayName: String {
        switch self {
        case .idle: return "Idle"
        case .requestingPermission: return "Requesting permission…"
        case .permissionDenied: return "Speech permission denied"
        case .unavailable(let message): return message
        case .starting: return "Starting…"
        case .listening: return "Listening"
        case .rollingOver: return "Listening"
        case .recovering(let message): return message
        case .stopped: return "Stopped"
        case .error(let message): return message
        }
    }
}

/// On-device speech recognition with a 45–50 second session rollover.
///
/// Every request forces `requiresOnDeviceRecognition = true`. Sessions are
/// replaced during micro-pauses (or at a hard maximum age) with a brief
/// overlap, and `TranscriptAssembler` removes duplicated boundary words so the
/// alignment cursor never resets.
@MainActor
final class OfflineSpeechEngine: ObservableObject {

    @Published private(set) var status: SpeechEngineStatus = .idle
    @Published private(set) var transcript: String = ""
    @Published private(set) var isOnDeviceAvailable = false
    @Published private(set) var localeIdentifier: String
    @Published private(set) var lastError: String?

    /// Receives the complete, overlap-deduplicated transcript on every update.
    var transcriptHandler: ((String) -> Void)?

    let capture: AudioCaptureManager

    private let sessionBox = RecognitionSessionBox()
    private var assembler = TranscriptAssembler()
    private let planner = SpeechSessionPlanner()

    private var recognizer: SpeechRecognizer?
    private let makeRecognizer: (Locale) -> SpeechRecognizer?
    private let authorize: () async -> Bool
    private let now: () -> TimeInterval
    private let sleep: (UInt64) async throws -> Void
    private var currentSession: RecognitionSession?
    private var previousSession: RecognitionSession?
    private var nextGeneration = 0

    private var locale: Locale
    private var isRunning = false
    private var isRollingOver = false
    private var restartAttempts = 0
    /// Incremented by every start and stop so a slow permission prompt or
    /// audio start cannot resurrect a session that was already cancelled.
    private var startGeneration = 0

    private var rolloverMonitor: Task<Void, Never>?
    private(set) var handoffTask: Task<Void, Never>?
    private(set) var restartTask: Task<Void, Never>?

    init(
        localeIdentifier: String = "en-US", capture: AudioCaptureManager? = nil,
        makeRecognizer: @escaping (Locale) -> SpeechRecognizer? = { SFSpeechRecognizer(locale: $0) },
        authorize: @escaping () async -> Bool = OfflineSpeechEngine.requestSpeechPermission,
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        sleep: @escaping (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0) }
    ) {
        self.makeRecognizer = makeRecognizer
        self.authorize = authorize
        self.now = now
        self.sleep = sleep
        self.localeIdentifier = localeIdentifier
        self.locale = Locale(identifier: localeIdentifier)
        self.capture = capture ?? AudioCaptureManager()
        refreshOnDeviceAvailability()
    }

    deinit {
        rolloverMonitor?.cancel()
        handoffTask?.cancel()
        restartTask?.cancel()
    }

    // MARK: - Configuration

    func apply(settings: AppSettings) {
        planner.policy.rolloverInterval = settings.sessionRolloverSeconds
        planner.policy.minimumAgeForSilenceRollover = max(20, settings.sessionRolloverSeconds - 10)
        capture.setPreferredInputDevice(uid: settings.inputDeviceUID)

        let newIdentifier = settings.speechLocaleIdentifier
        guard newIdentifier != localeIdentifier else { return }

        // Locale changes are coordinated by AppState: it restarts the active
        // mode after this call when a presentation is running. Do not spawn an
        // untracked task that could race the presentation lifecycle.
        if isRunning {
            stop()
        }
        localeIdentifier = newIdentifier
        locale = Locale(identifier: newIdentifier)
        refreshOnDeviceAvailability()
    }

    func refreshOnDeviceAvailability() {
        let recognizer = makeRecognizer(locale)
        isOnDeviceAvailable = recognizer?.supportsOnDeviceRecognition ?? false
    }

    // MARK: - Lifecycle

    func start() async {
        guard !isRunning else { return }

        startGeneration &+= 1
        let generation = startGeneration

        status = .requestingPermission
        guard await authorize() else {
            guard generation == startGeneration else { return }
            lastError = "Speech recognition permission was denied."
            status = .permissionDenied
            return
        }
        guard !Task.isCancelled, generation == startGeneration else { return }

        guard let recognizer = makeRecognizer(locale) else {
            let message = "Speech recognition is unavailable for \(localeIdentifier)."
            lastError = message
            status = .unavailable(message)
            return
        }

        guard recognizer.supportsOnDeviceRecognition else {
            isOnDeviceAvailable = false
            let message = "On-device dictation is not available for \(localeIdentifier). "
                + "Enable Dictation in System Settings, or switch to VAD/Manual mode."
            lastError = message
            status = .unavailable(message)
            return
        }
        isOnDeviceAvailable = true
        self.recognizer = recognizer

        guard recognizer.isAvailable else {
            let message = "Speech recognition is temporarily unavailable. Try again in a moment."
            lastError = message
            status = .unavailable(message)
            return
        }

        // A microphone test may have left the capture running with no buffer
        // handler. Stop it so the new tap is installed with the speech handler.
        if capture.isRunning {
            capture.stop()
        }

        isRunning = true
        isRollingOver = false
        restartAttempts = 0
        assembler.reset()
        transcript = ""
        transcriptHandler?("")
        status = .starting

        capture.bufferHandler = { [sessionBox] buffer in
            sessionBox.append(buffer)
        }
        capture.failureHandler = { [weak self] message in
            Task { @MainActor in
                self?.handleCaptureFailure(message)
            }
        }

        guard let session = makeSession() else {
            isRunning = false
            status = .error("Could not start a recognition session.")
            return
        }
        currentSession = session
        sessionBox.setRequests([session.request])
        planner.reset()
        planner.beginSession(at: now())

        do {
            try await capture.start()
        } catch {
            guard generation == startGeneration else { return }
            session.request.endAudio()
            session.cancel()
            sessionBox.clear()
            capture.bufferHandler = nil
            capture.failureHandler = nil
            currentSession = nil
            isRunning = false
            lastError = error.localizedDescription
            status = .error(error.localizedDescription)
            return
        }

        // stop() or a newer start() may have run while the microphone was
        // starting. Only the current generation may publish a listening state.
        guard !Task.isCancelled, generation == startGeneration, isRunning else {
            if generation == startGeneration {
                capture.bufferHandler = nil
                capture.failureHandler = nil
                capture.stop()
                session.request.endAudio()
                session.cancel()
                sessionBox.clear()
                currentSession = nil
                isRunning = false
            }
            return
        }

        status = .listening
        startRolloverMonitor()
    }

    func stop() {
        startGeneration &+= 1
        isRunning = false
        isRollingOver = false
        rolloverMonitor?.cancel()
        handoffTask?.cancel()
        restartTask?.cancel()
        sessionBox.clear()
        assembler.clearPendingTail()

        for session in [previousSession, currentSession].compactMap({ $0 }) {
            session.request.endAudio()
            session.cancel()
        }
        previousSession = nil
        currentSession = nil

        capture.bufferHandler = nil
        capture.failureHandler = nil
        capture.stop()
        status = .stopped
    }

    func setLocale(_ identifier: String) async {
        guard identifier != localeIdentifier else { return }

        let wasRunning = isRunning
        stop()
        localeIdentifier = identifier
        locale = Locale(identifier: identifier)
        refreshOnDeviceAvailability()

        if wasRunning {
            await start()
        }
    }

    // MARK: - Permissions

    private nonisolated static func requestSpeechPermission() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { authorizationStatus in
                    continuation.resume(returning: authorizationStatus == .authorized)
                }
            }
        default:
            return false
        }
    }

    // MARK: - Recognition sessions

    private struct RecognitionSession {
        let request: SFSpeechAudioBufferRecognitionRequest
        let cancel: () -> Void
        let generation: Int
    }

    /// Thread-safe handoff between the audio thread and session rollovers.
    private final class RecognitionSessionBox: @unchecked Sendable {
        private let lock = NSLock()
        private var requests: [SFSpeechAudioBufferRecognitionRequest] = []

        func setRequests(_ newRequests: [SFSpeechAudioBufferRecognitionRequest]) {
            lock.lock()
            requests = newRequests
            lock.unlock()
        }

        func append(_ buffer: AVAudioPCMBuffer) {
            lock.lock()
            defer { lock.unlock() }
            for request in requests {
                request.append(buffer)
            }
        }

        func clear() {
            setRequests([])
        }
    }

    private func makeSession() -> RecognitionSession? {
        guard let recognizer else { return nil }

        let generation = nextGeneration
        nextGeneration += 1

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        request.taskHint = .dictation
        request.addsPunctuation = true

        let cancel = recognizer.listen(request) { [weak self] text, final, error in
            self?.handle(text: text, final: final, error: error, generation: generation)
        }
        return RecognitionSession(request: request, cancel: cancel, generation: generation)
    }

    private func handle(
        text: String?, final: Bool,
        error: Error?,
        generation: Int
    ) {
        guard isRunning else { return }

        if let current = currentSession, generation == current.generation {
            handleCurrentSession(text: text, final: final, error: error)
        } else if isRollingOver,
                  let previous = previousSession,
                  generation == previous.generation {
            handleRetiringSession(text: text, final: final, error: error)
        }
    }

    private func handleCurrentSession(
        text: String?, final: Bool,
        error: Error?
    ) {
        if let text {
            assembler.updateCurrent(text)
            publishTranscript()

            if status == .rollingOver || status.isRecovering {
                status = .listening
            }
            restartAttempts = 0
            lastError = nil

            if final {
                performRollover()
                return
            }
        }

        if let error {
            handleRecognitionError(error)
        }
    }

    /// Handles results from the session that is being retired.
    ///
    /// Both the old and new requests receive audio for the 400 ms overlap. The
    /// old task can still emit trailing or final words that the new task never
    /// heard, so they are staged in the assembler's pending tail and folded in
    /// before the old task is cancelled. `TranscriptAssembler.merge` removes
    /// any boundary words the new task re-recognized.
    private func handleRetiringSession(
        text: String?, final: Bool,
        error: Error?
    ) {
        if let text {
            assembler.updatePendingTail(text)
            publishTranscript()

            if final {
                assembler.commitPendingTail()
                publishTranscript()
            }
        }

        if let error {
            // The replacement session is already listening. An error from the
            // retiring task must not restart the pipeline.
            NSLog(
                "Subtle: retiring recognition session ended with error: %@",
                error.localizedDescription
            )
        }
    }

    private func publishTranscript() {
        let fullTranscript = assembler.fullTranscript
        transcript = fullTranscript
        transcriptHandler?(fullTranscript)
    }

    /// Replaces the active recognition request with a fresh one, overlapping
    /// the handoff briefly so no words at the boundary are lost.
    private func performRollover() {
        guard isRunning, let newSession = makeSession() else { return }

        handoffTask?.cancel()
        isRollingOver = true
        status = .rollingOver

        // Fold in any tail from an earlier retiring session before it is
        // replaced, then commit the current session's transcript.
        assembler.commitPendingTail()
        assembler.commitCurrent()
        publishTranscript()

        let sessionsToEnd = [previousSession, currentSession].compactMap { $0 }
        previousSession = currentSession
        currentSession = newSession

        if let oldSession = previousSession {
            sessionBox.setRequests([oldSession.request, newSession.request])
        } else {
            sessionBox.setRequests([newSession.request])
        }
        planner.beginSession(at: now())

        handoffTask = Task { [weak self, sleep] in
            try? await sleep(400_000_000)
            guard !Task.isCancelled, let self else { return }
            guard let current = self.currentSession,
                  current.generation == newSession.generation
            else { return }

            self.sessionBox.setRequests([newSession.request])

            // The retiring task may have produced trailing words during the
            // overlap. Commit them before cancelling the task so nothing is
            // lost at the session boundary.
            self.assembler.commitPendingTail()
            self.publishTranscript()

            for session in sessionsToEnd {
                session.request.endAudio()
                session.cancel()
            }
            self.previousSession = nil
            self.isRollingOver = false

            if self.isRunning, self.status == .rollingOver {
                self.status = .listening
            }
        }
    }

    // MARK: - Recovery

    private func handleCaptureFailure(_ message: String) {
        guard isRunning else { return }
        stop()
        lastError = message
        status = .error(message)
    }

    private func handleRecognitionError(_ error: Error) {
        guard isRunning else { return }

        let nsError = error as NSError
        let benignCodes = [203, 216, 1101, 1110]
        if nsError.domain == "kAFAssistantErrorDomain", benignCodes.contains(nsError.code) {
            status = .recovering("Reconnecting speech recognition…")
            scheduleRestart()
            return
        }

        // Publish a recoverable state so the retry backoff actually runs.
        // Only an exhausted retry budget escalates to `.error`.
        lastError = error.localizedDescription
        status = .recovering(error.localizedDescription)
        scheduleRestart()
    }

    private func scheduleRestart() {
        guard isRunning else { return }

        restartAttempts += 1
        if restartAttempts > 5 {
            let message = "Speech recognition stopped repeatedly. Switch to VAD or Manual mode."
            stop()
            lastError = message
            status = .error(message)
            return
        }

        let delay = min(0.5 * pow(2, Double(restartAttempts - 1)), 4)
        restartTask?.cancel()
        restartTask = Task { [weak self, sleep] in
            try? await sleep(UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self, self.isRunning else { return }
            self.performRollover()
        }
    }

    // MARK: - Rollover monitor

    private func startRolloverMonitor() {
        rolloverMonitor?.cancel()
        rolloverMonitor = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self, self.isRunning else { return }
                self.checkRollover()
            }
        }
    }

    func checkRollover() {
        guard !isRollingOver, currentSession != nil else { return }

        let now = now()
        if planner.shouldRollOver(at: now, silenceDuration: capture.silenceDuration) != nil {
            performRollover()
        }
    }
}

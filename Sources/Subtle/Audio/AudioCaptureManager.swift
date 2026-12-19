import AudioToolbox
import AVFoundation
import Combine
import Foundation
import SubtleCore

enum AudioCaptureError: LocalizedError {
    case permissionDenied
    case noInputDevice
    case invalidFormat
    case engineStartFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Microphone access was denied. Enable it in System Settings › Privacy & Security › Microphone."
        case .noInputDevice:
            return "No microphone input device is available."
        case .invalidFormat:
            return "The microphone reported an invalid audio format."
        case .engineStartFailed(let message):
            return "The audio engine could not start: \(message)"
        }
    }
}

/// Microphone capture with hardware-format resilience.
///
/// Owns the `AVAudioEngine`, installs a tap using whatever format the current
/// input device reports, computes RMS for VAD and the level meter, and rebuilds
/// the tap when the audio route changes. Never installs a tap with a zero
/// sample rate, which is the usual crash when a device disappears.
@MainActor
final class AudioCaptureManager: ObservableObject {

    @Published private(set) var isRunning = false
    @Published private(set) var level: Float = 0
    @Published private(set) var isSpeaking = false
    @Published private(set) var silenceDuration: TimeInterval = 0
    @Published private(set) var isMicSilent = false
    @Published private(set) var inputDeviceName: String?
    @Published private(set) var lastError: String?

    /// Called on the audio thread with each captured buffer.
    var bufferHandler: ((AVAudioPCMBuffer) -> Void)?
    /// Called when the microphone cannot be rebuilt (for example, it was revoked).
    var failureHandler: ((String) -> Void)?

    private let engine = AVAudioEngine()
    private let vad = VADDetector()
    private let deviceObserver = AudioDeviceObserver()

    private var isTapInstalled = false
    private var preferredInputDeviceUID: String?
    private var isRestarting = false
    /// Monotonic clock, matching `VADDetector`; wall-clock changes (time zone,
    /// manual date edits) must not fabricate or hide microphone silence.
    private var lastSpeechUptime: TimeInterval = ProcessInfo.processInfo.systemUptime
    private var observers: [NSObjectProtocol] = []
    private(set) var restartTask: Task<Void, Never>?

    struct Input {
        let authorize: () async -> Bool
        let start: () throws -> Void
    }

    private let input: Input?
    private let now: () -> TimeInterval
    private var generation = 0

    init(input: Input? = nil, now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.input = input
        self.now = now
        guard input == nil else { return }

        deviceObserver.onChange = { [weak self] in
            Task { @MainActor in
                self?.handleInputDeviceChange()
            }
        }

        observers.append(NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleConfigurationChange()
            }
        })

        refreshInputDeviceName()
    }

    deinit {
        restartTask?.cancel()
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        deviceObserver.stop()
    }

    // MARK: - Public control

    func setPreferredInputDevice(uid: String?) {
        guard preferredInputDeviceUID != uid else { return }
        preferredInputDeviceUID = uid
        refreshInputDeviceName()
        if isRunning {
            scheduleRestart()
        }
    }

    func setVADSensitivity(_ value: Double) {
        var configuration = vad.configuration
        configuration.sensitivity = min(max(value, 0), 1)
        vad.configuration = configuration
    }

    func start() async throws {
        guard !isRunning else { return }

        generation &+= 1
        let attempt = generation
        let granted = await requestMicrophonePermission()
        guard !Task.isCancelled, generation == attempt else { throw CancellationError() }
        guard granted else {
            throw AudioCaptureError.permissionDenied
        }
        guard input != nil || AudioDeviceObserver.defaultInputDevice() != nil else {
            throw AudioCaptureError.noInputDevice
        }

        if input == nil { deviceObserver.start() }
        lastError = nil
        do {
            try startEngine()
        } catch {
            deviceObserver.stop()
            throw error
        }

        isRunning = true
        resetLevels()
    }

    func stop() {
        generation &+= 1
        restartTask?.cancel()
        isRestarting = false
        removeTap()
        engine.stop()
        engine.reset()
        deviceObserver.stop()

        isRunning = false
        resetLevels()
    }

    private func resetLevels() {
        lastSpeechUptime = now()
        level = 0
        isSpeaking = false
        silenceDuration = 0
        isMicSilent = false
        vad.reset()
    }

    // MARK: - Permissions

    private func requestMicrophonePermission() async -> Bool {
        if let input { return await input.authorize() }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    continuation.resume(returning: granted)
                }
            }
        default:
            return false
        }
    }

    // MARK: - Engine lifecycle

    static func validFormat(rate: Double, channels: UInt32) -> Bool {
        rate.isFinite && rate > 0 && channels > 0
    }

    static func captureFormat(output: AVAudioFormat, fallback: @autoclosure () -> AVAudioFormat) throws -> AVAudioFormat {
        let format = validFormat(rate: output.sampleRate, channels: output.channelCount) ? output : fallback()
        guard validFormat(rate: format.sampleRate, channels: format.channelCount) else {
            throw AudioCaptureError.invalidFormat
        }
        return format
    }

    private func startEngine() throws {
        if let input { return try input.start() }
        guard let inputDevice = AudioDeviceObserver.defaultInputDevice() else {
            throw AudioCaptureError.noInputDevice
        }

        switch applyPreferredDevice() {
        case .notRequested, .applied:
            refreshInputDeviceName()
        case .failed(let reason):
            // Keep the displayed device honest: capture falls back to the
            // system default when the preferred device cannot be selected.
            inputDeviceName = inputDevice.name
            lastError = "Could not use the selected microphone. Using the system default."
            NSLog(
                "Subtle: failed to select preferred input device %@: %@",
                preferredInputDeviceUID ?? "<none>",
                reason
            )
        }

        let inputNode = engine.inputNode
        let format = try Self.captureFormat(
            output: inputNode.outputFormat(forBus: 0), fallback: inputNode.inputFormat(forBus: 0)
        )

        let tapGeneration = generation
        let bufferHandler = self.bufferHandler
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            let rms = Self.rootMeanSquare(of: buffer)
            bufferHandler?(buffer)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == tapGeneration else { return }
                self.applyAudioLevel(rms)
            }
        }
        isTapInstalled = true

        engine.prepare()
        do {
            try engine.start()
        } catch {
            removeTap()
            throw AudioCaptureError.engineStartFailed(error.localizedDescription)
        }
    }

    private enum PreferredDeviceResult {
        case notRequested
        case applied
        case failed(String)
    }

    /// Points the input audio unit at the user's preferred device.
    ///
    /// Returns a failure description instead of silently ignoring a non-zero
    /// `OSStatus`, so the caller can fall back to the system default and leave
    /// a diagnostic trail.
    private func applyPreferredDevice() -> PreferredDeviceResult {
        guard let uid = preferredInputDeviceUID else {
            return .notRequested
        }
        guard let deviceID = AudioDeviceObserver.deviceID(forUID: uid) else {
            return .failed("the device is not available")
        }
        guard let audioUnit = engine.inputNode.audioUnit else {
            return .failed("the input audio unit is not available")
        }

        var mutableDeviceID = deviceID
        let status = AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &mutableDeviceID,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )

        guard status == noErr else {
            return .failed("AudioUnitSetProperty returned OSStatus \(status)")
        }
        return .applied
    }

    private func removeTap() {
        guard isTapInstalled else { return }
        engine.inputNode.removeTap(onBus: 0)
        isTapInstalled = false
    }

    // MARK: - Route changes

    func handleConfigurationChange() {
        guard isRunning else { return }
        refreshInputDeviceName()
        scheduleRestart()
    }

    private func handleInputDeviceChange() {
        refreshInputDeviceName()
        if isRunning {
            scheduleRestart()
        }
    }

    private func scheduleRestart() {
        guard isRunning, !isRestarting else { return }
        isRestarting = true
        restartTask?.cancel()

        restartTask = Task { [weak self] in
            // Let the audio system settle before rebuilding the tap.
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled, let self, self.isRunning else { return }

            // Discard queued levels and speech/silence history from the retired input.
            self.generation &+= 1
            self.removeTap()
            self.engine.stop()
            self.engine.reset()
            self.resetLevels()

            self.lastError = nil
            do {
                try self.startEngine()
            } catch {
                self.lastError = error.localizedDescription
                self.isRestarting = false
                self.stop()
                self.failureHandler?(error.localizedDescription)
                return
            }

            self.isRestarting = false
        }
    }

    // MARK: - Level and VAD

    func applyAudioLevel(_ rms: Float) {
        guard isRunning else { return }

        let state = vad.process(rms: rms, at: now())
        level = state.displayLevel
        isSpeaking = state.isSpeaking
        silenceDuration = state.silenceDuration

        if state.isSpeaking {
            lastSpeechUptime = now()
            isMicSilent = false
        } else if now() - lastSpeechUptime > 6 {
            isMicSilent = true
        }
    }

    private func refreshInputDeviceName() {
        guard input == nil else { return }
        if let uid = preferredInputDeviceUID,
           let device = AudioDeviceObserver.inputDevices().first(where: { $0.id == uid }) {
            inputDeviceName = device.name
        } else {
            inputDeviceName = AudioDeviceObserver.defaultInputDevice()?.name
        }
    }

    /// Computes a 0…1 level for whatever PCM layout the hardware reports.
    ///
    /// Bluetooth HFP and some USB interfaces deliver 16- or 32-bit integer
    /// samples, and interleaved buffers store every channel in a single
    /// pointer. Previously those cases returned zero, freezing VAD and the
    /// level meter.
    private nonisolated static func rootMeanSquare(of buffer: AVAudioPCMBuffer) -> Float {
        let frameCount = Int(buffer.frameLength)
        let channelCount = Int(buffer.format.channelCount)
        guard frameCount > 0, channelCount > 0 else { return 0 }

        let isInterleaved = buffer.format.isInterleaved

        if let channelData = buffer.floatChannelData {
            if isInterleaved {
                return PCMLevel.rootMeanSquare(
                    UnsafeBufferPointer(
                        start: channelData[0],
                        count: frameCount * channelCount
                    )
                )
            }
            var levels: [Float] = []
            levels.reserveCapacity(channelCount)
            for channel in 0..<channelCount {
                levels.append(
                    PCMLevel.rootMeanSquare(
                        UnsafeBufferPointer(
                            start: channelData[channel],
                            count: frameCount
                        )
                    )
                )
            }
            return PCMLevel.combined(levels)
        }

        if let channelData = buffer.int16ChannelData {
            if isInterleaved {
                return PCMLevel.rootMeanSquare(
                    UnsafeBufferPointer(
                        start: channelData[0],
                        count: frameCount * channelCount
                    )
                )
            }
            var levels: [Float] = []
            levels.reserveCapacity(channelCount)
            for channel in 0..<channelCount {
                levels.append(
                    PCMLevel.rootMeanSquare(
                        UnsafeBufferPointer(
                            start: channelData[channel],
                            count: frameCount
                        )
                    )
                )
            }
            return PCMLevel.combined(levels)
        }

        if let channelData = buffer.int32ChannelData {
            if isInterleaved {
                return PCMLevel.rootMeanSquare(
                    UnsafeBufferPointer(
                        start: channelData[0],
                        count: frameCount * channelCount
                    )
                )
            }
            var levels: [Float] = []
            levels.reserveCapacity(channelCount)
            for channel in 0..<channelCount {
                levels.append(
                    PCMLevel.rootMeanSquare(
                        UnsafeBufferPointer(
                            start: channelData[channel],
                            count: frameCount
                        )
                    )
                )
            }
            return PCMLevel.combined(levels)
        }

        return 0
    }
}

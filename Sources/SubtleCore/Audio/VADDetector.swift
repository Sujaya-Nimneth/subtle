import Foundation

public struct VADConfiguration: Equatable, Sendable {
    /// Base RMS threshold; scaled by `sensitivity`.
    public var speechThreshold: Float
    /// How long the detector stays in the speaking state after the last loud sample.
    public var silenceGrace: TimeInterval
    /// Smoothing time constant while the level rises.
    public var attackTime: TimeInterval
    /// Smoothing time constant while the level falls.
    public var releaseTime: TimeInterval
    /// 0 = less sensitive (higher threshold), 1 = more sensitive (lower threshold).
    public var sensitivity: Double

    public init(
        speechThreshold: Float = 0.012,
        silenceGrace: TimeInterval = 0.35,
        attackTime: TimeInterval = 0.05,
        releaseTime: TimeInterval = 0.25,
        sensitivity: Double = 0.5
    ) {
        self.speechThreshold = speechThreshold
        self.silenceGrace = silenceGrace
        self.attackTime = attackTime
        self.releaseTime = releaseTime
        self.sensitivity = sensitivity
    }
}

public struct VADState: Equatable, Sendable {
    public let isSpeaking: Bool
    public let rms: Float
    public let smoothedRMS: Float
    /// 0…1 meter value mapped from −60 dBFS to 0 dBFS.
    public let displayLevel: Float
    public let silenceDuration: TimeInterval
    public let lastSpeechTime: TimeInterval?

    public init(
        isSpeaking: Bool,
        rms: Float,
        smoothedRMS: Float,
        displayLevel: Float,
        silenceDuration: TimeInterval,
        lastSpeechTime: TimeInterval?
    ) {
        self.isSpeaking = isSpeaking
        self.rms = rms
        self.smoothedRMS = smoothedRMS
        self.displayLevel = displayLevel
        self.silenceDuration = silenceDuration
        self.lastSpeechTime = lastSpeechTime
    }
}

/// RMS-based voice-activity detector with attack/release smoothing.
///
/// Pure Swift with an injected clock, so behavior is deterministic in tests and
/// identical on the audio thread or the main thread.
public final class VADDetector {

    public var configuration: VADConfiguration
    public private(set) var isSpeaking = false
    public private(set) var smoothedRMS: Float = 0
    public private(set) var lastSpeechTime: TimeInterval?

    private var firstProcessTime: TimeInterval?
    private var lastProcessTime: TimeInterval?

    public init(configuration: VADConfiguration = VADConfiguration()) {
        self.configuration = configuration
    }

    public func reset() {
        isSpeaking = false
        smoothedRMS = 0
        lastSpeechTime = nil
        firstProcessTime = nil
        lastProcessTime = nil
    }

    public func process(rms: Float, at time: TimeInterval) -> VADState {
        let clampedRMS = min(max(rms, 0), 1)

        let deltaTime: TimeInterval
        if let lastProcessTime {
            deltaTime = max(0, min(time - lastProcessTime, 0.25))
        } else {
            deltaTime = 0.02
        }
        lastProcessTime = time
        if firstProcessTime == nil {
            firstProcessTime = time
        }

        let sensitivity = Float(min(max(configuration.sensitivity, 0), 1))
        let threshold = max(0.0005, configuration.speechThreshold * (1.6 - sensitivity))
        let aboveThreshold = clampedRMS >= threshold

        if aboveThreshold {
            isSpeaking = true
            lastSpeechTime = time
        } else if isSpeaking,
                  let lastSpeechTime,
                  time - lastSpeechTime >= configuration.silenceGrace {
            isSpeaking = false
        }

        let smoothingTime = aboveThreshold ? configuration.attackTime : configuration.releaseTime
        let coefficient: Float = smoothingTime <= 0
            ? 1
            : Float(min(1, deltaTime / smoothingTime))
        smoothedRMS += (clampedRMS - smoothedRMS) * coefficient

        let decibels = 20 * log10(max(smoothedRMS, 1e-7))
        let displayLevel = Float(min(max((decibels + 60) / 60, 0), 1))

        let silenceDuration: TimeInterval
        if isSpeaking {
            silenceDuration = 0
        } else if let lastSpeechTime {
            silenceDuration = max(0, time - lastSpeechTime)
        } else if let firstProcessTime {
            silenceDuration = max(0, time - firstProcessTime)
        } else {
            silenceDuration = 0
        }

        return VADState(
            isSpeaking: isSpeaking,
            rms: clampedRMS,
            smoothedRMS: smoothedRMS,
            displayLevel: displayLevel,
            silenceDuration: silenceDuration,
            lastSpeechTime: lastSpeechTime
        )
    }
}

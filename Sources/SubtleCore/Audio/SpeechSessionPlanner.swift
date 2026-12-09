import Foundation

public struct SpeechSessionPolicy: Equatable, Sendable {
    /// Hard rollover age. Apple's recognizer degrades around 60 seconds.
    public var rolloverInterval: TimeInterval
    /// Minimum session age before a micro-pause may trigger an early rollover.
    public var minimumAgeForSilenceRollover: TimeInterval
    /// Silence duration that counts as a safe handoff point.
    public var silenceThreshold: TimeInterval

    public init(
        rolloverInterval: TimeInterval = 46,
        minimumAgeForSilenceRollover: TimeInterval = 34,
        silenceThreshold: TimeInterval = 0.4
    ) {
        self.rolloverInterval = rolloverInterval
        self.minimumAgeForSilenceRollover = minimumAgeForSilenceRollover
        self.silenceThreshold = silenceThreshold
    }
}

public enum RolloverReason: String, Equatable, Sendable {
    case maximumAge
    case microPause
}

/// Decides when a recognition request should be replaced.
///
/// Rollover is attempted during a detected micro-pause once the session is old
/// enough, with a hard maximum age as a backstop. Keeping this pure makes the
/// 60-second safeguard deterministic and testable.
public final class SpeechSessionPlanner {

    public var policy: SpeechSessionPolicy
    public private(set) var sessionStartTime: TimeInterval?

    public init(policy: SpeechSessionPolicy = SpeechSessionPolicy()) {
        self.policy = policy
    }

    public func beginSession(at time: TimeInterval) {
        sessionStartTime = time
    }

    public func reset() {
        sessionStartTime = nil
    }

    public func sessionAge(at time: TimeInterval) -> TimeInterval {
        guard let sessionStartTime else { return 0 }
        return max(0, time - sessionStartTime)
    }

    public func shouldRollOver(
        at time: TimeInterval,
        silenceDuration: TimeInterval
    ) -> RolloverReason? {
        guard let sessionStartTime else { return nil }
        let age = max(0, time - sessionStartTime)

        if age >= policy.rolloverInterval {
            return .maximumAge
        }
        if age >= policy.minimumAgeForSilenceRollover,
           silenceDuration >= policy.silenceThreshold {
            return .microPause
        }
        return nil
    }
}

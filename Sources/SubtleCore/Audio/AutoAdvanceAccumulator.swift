import Foundation

/// Converts elapsed time and a words-per-minute rate into whole-word advances.
///
/// Used by VAD-paced and fixed-WPM modes. The accumulator carries fractional
/// words between frames so the average speed is exact even at 60 Hz.
public struct AutoAdvanceAccumulator: Equatable, Sendable {

    public private(set) var accumulatedWords: Double

    public init() {
        accumulatedWords = 0
    }

    public mutating func advance(
        deltaTime: TimeInterval,
        wordsPerMinute: Double,
        isActive: Bool
    ) -> Int {
        guard isActive, wordsPerMinute > 0, deltaTime > 0 else { return 0 }

        // A long stall (sleep, debugger) should not dump a burst of words.
        let clampedDelta = min(deltaTime, 0.5)
        accumulatedWords += wordsPerMinute / 60 * clampedDelta

        let wholeWords = Int(accumulatedWords)
        accumulatedWords -= Double(wholeWords)
        return wholeWords
    }

    public mutating func reset() {
        accumulatedWords = 0
    }
}

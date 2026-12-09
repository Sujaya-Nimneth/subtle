import CoreGraphics
import Foundation
import SubtleCore

/// Scenarios for scroll smoothing and timed auto-advance.
public enum InteractionScenarios {

    // MARK: - Smooth scrolling

    public static func smoothScrollConverges() throws {
        var model = SmoothScrollModel(targetOffset: 100)
        var previous: CGFloat = 0

        for _ in 0..<180 {
            let value = model.update(deltaTime: 1.0 / 60.0)
            try expect(value >= previous, "scroll must be monotonic")
            try expect(value <= 100.001, "scroll must not overshoot")
            previous = value
        }

        try expect(abs(model.currentOffset - 100) < 0.5, "scroll should reach the target")
    }

    public static func smoothScrollSnaps() throws {
        var model = SmoothScrollModel(targetOffset: 50)
        model.snap(to: 25)
        try expectEqual(model.currentOffset, 25)
        try expectEqual(model.targetOffset, 25)
        try expectEqual(model.update(deltaTime: 1.0 / 60.0), 25)
    }

    public static func smoothScrollResponsiveness() throws {
        var fast = SmoothScrollModel(targetOffset: 100, responsiveness: 0.95)
        var slow = SmoothScrollModel(targetOffset: 100, responsiveness: 0.2)

        for _ in 0..<10 {
            _ = fast.update(deltaTime: 1.0 / 60.0)
            _ = slow.update(deltaTime: 1.0 / 60.0)
        }

        try expect(fast.currentOffset > slow.currentOffset, "higher responsiveness should converge faster")
    }

    public static func smoothScrollClampsDelta() throws {
        var model = SmoothScrollModel(targetOffset: 100)
        let value = model.update(deltaTime: 10)
        try expect(value < 100, "a huge delta must not overshoot")
        try expect(value > 0)

        let same = model.update(deltaTime: 0)
        try expectEqual(same, value)

        var downward = SmoothScrollModel(currentOffset: 100, targetOffset: 0)
        _ = downward.update(deltaTime: 1.0 / 60.0)
        try expect(downward.currentOffset < 100)
    }

    // MARK: - Auto-advance

    public static func autoAdvanceAccumulatesWords() throws {
        var accumulator = AutoAdvanceAccumulator()
        var total = 0
        for _ in 0..<10 {
            total += accumulator.advance(deltaTime: 0.1, wordsPerMinute: 120, isActive: true)
        }
        try expectEqual(total, 2, "120 WPM for one second is two words")
    }

    public static func autoAdvanceIgnoresInactiveTime() throws {
        var accumulator = AutoAdvanceAccumulator()
        let words = accumulator.advance(deltaTime: 1, wordsPerMinute: 140, isActive: false)
        try expectEqual(words, 0)
        try expectEqual(accumulator.accumulatedWords, 0)
    }

    public static func autoAdvanceCarriesRemainder() throws {
        var accumulator = AutoAdvanceAccumulator()
        var total = 0
        for _ in 0..<5 {
            total += accumulator.advance(deltaTime: 0.1, wordsPerMinute: 140, isActive: true)
        }
        try expectEqual(total, 1)
        try expect(accumulator.accumulatedWords > 0.1, "fractional words should carry")

        accumulator.reset()
        try expectEqual(accumulator.accumulatedWords, 0)
    }

    public static func autoAdvanceClampsLongStalls() throws {
        var accumulator = AutoAdvanceAccumulator()
        let words = accumulator.advance(deltaTime: 10, wordsPerMinute: 120, isActive: true)
        try expectEqual(words, 1, "a long stall must not dump a burst of words")
    }

    public static func autoAdvanceZeroWPM() throws {
        var accumulator = AutoAdvanceAccumulator()
        try expectEqual(accumulator.advance(deltaTime: 1, wordsPerMinute: 0, isActive: true), 0)
    }
}

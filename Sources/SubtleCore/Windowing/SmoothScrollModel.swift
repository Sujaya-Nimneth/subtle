import CoreGraphics
import Foundation

/// Critically damped scroll interpolation for the reading focal line.
///
/// The overlay never jumps word-by-word: each frame moves a fraction of the
/// remaining distance to the target offset, with a time constant derived from
/// the user's smoothness preference. Pure math, testable without a display.
public struct SmoothScrollModel: Equatable, Sendable {

    public var currentOffset: CGFloat
    public var targetOffset: CGFloat
    /// 0…1; higher values converge faster.
    public var responsiveness: Double

    public init(
        currentOffset: CGFloat = 0,
        targetOffset: CGFloat = 0,
        responsiveness: Double = 0.82
    ) {
        self.currentOffset = currentOffset
        self.targetOffset = targetOffset
        self.responsiveness = responsiveness
    }

    @discardableResult
    public mutating func update(deltaTime: TimeInterval) -> CGFloat {
        let clampedDelta = max(0, min(deltaTime, 0.1))
        guard clampedDelta > 0 else { return currentOffset }

        let clampedResponsiveness = min(max(responsiveness, 0), 1)
        let timeConstant = 0.02 + (1 - clampedResponsiveness) * 0.45
        let alpha = 1 - exp(-clampedDelta / max(timeConstant, 0.001))

        currentOffset += (targetOffset - currentOffset) * CGFloat(alpha)

        if abs(targetOffset - currentOffset) < 0.1 {
            currentOffset = targetOffset
        }
        return currentOffset
    }

    public mutating func snap(to offset: CGFloat) {
        currentOffset = offset
        targetOffset = offset
    }
}

import CoreGraphics

/// The screen facts needed to compute a notch layout.
///
/// Mirrors the relevant `NSScreen` properties so the geometry math can be unit
/// tested without a display attached.
public struct ScreenMetrics: Equatable, Sendable {
    /// Full screen frame in global coordinates (bottom-left origin).
    public let frame: CGRect
    public let visibleFrame: CGRect
    /// `NSScreen.safeAreaInsets.top`; the notch/menu-bar height on notched Macs.
    public let safeAreaTop: CGFloat
    /// Menu-bar segments on either side of the camera housing, when present.
    public let auxiliaryTopLeftArea: CGRect?
    public let auxiliaryTopRightArea: CGRect?
    public let displayID: UInt32
    public let name: String

    public init(
        frame: CGRect,
        visibleFrame: CGRect,
        safeAreaTop: CGFloat,
        auxiliaryTopLeftArea: CGRect?,
        auxiliaryTopRightArea: CGRect?,
        displayID: UInt32,
        name: String
    ) {
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.safeAreaTop = safeAreaTop
        self.auxiliaryTopLeftArea = auxiliaryTopLeftArea
        self.auxiliaryTopRightArea = auxiliaryTopRightArea
        self.displayID = displayID
        self.name = name
    }
}

/// Concrete frames for every overlay state, in screen coordinates.
public struct NotchLayout: Equatable, Sendable {
    public let hasPhysicalNotch: Bool
    /// The hardware camera-housing rectangle; `.zero` on non-notch displays.
    public let notchFrame: CGRect
    public let collapsedFrame: CGRect
    public let expandedFrame: CGRect
    /// Invisible strip along the top edge used for hover-to-reveal in click-through mode.
    public let hoverStripFrame: CGRect
    /// Vertical padding the SwiftUI content needs so text starts below the camera.
    public let contentTopInset: CGFloat
    public let cornerRadius: CGFloat

    public init(
        hasPhysicalNotch: Bool,
        notchFrame: CGRect,
        collapsedFrame: CGRect,
        expandedFrame: CGRect,
        hoverStripFrame: CGRect,
        contentTopInset: CGFloat,
        cornerRadius: CGFloat
    ) {
        self.hasPhysicalNotch = hasPhysicalNotch
        self.notchFrame = notchFrame
        self.collapsedFrame = collapsedFrame
        self.expandedFrame = expandedFrame
        self.hoverStripFrame = hoverStripFrame
        self.contentTopInset = contentTopInset
        self.cornerRadius = cornerRadius
    }
}

/// Pure geometry for the notch overlay.
///
/// All frames use AppKit screen coordinates: origin at the bottom-left of the
/// global display space, with the overlay anchored to the top edge.
public enum NotchGeometryCalculator {

    public static let fallbackCollapsedHeight: CGFloat = 6
    public static let fallbackNotchHeight: CGFloat = 32
    public static let fallbackTopInset: CGFloat = 10
    public static let screenEdgeMargin: CGFloat = 12
    public static let hoverStripHeight: CGFloat = 10
    public static let minimumExpandedWidth: CGFloat = 320
    public static let notchContentWidthBonus: CGFloat = 120
    public static let fallbackMinimumExpandedWidth: CGFloat = 420

    public static func layout(
        for metrics: ScreenMetrics,
        expandedContentWidth: CGFloat,
        expandedContentHeight: CGFloat
    ) -> NotchLayout {
        let screen = metrics.frame
        let hasNotch = detectPhysicalNotch(metrics)
        let notchWidth = hasNotch ? computedNotchWidth(metrics) : 0
        let notchHeight = hasNotch ? min(max(metrics.safeAreaTop, fallbackNotchHeight), 80) : 0

        let notchFrame = hasNotch
            ? CGRect(
                x: screen.midX - notchWidth / 2,
                y: screen.maxY - notchHeight,
                width: notchWidth,
                height: notchHeight
            )
            : .zero

        let menuBarHeight = max(
            0,
            min(metrics.frame.maxY - metrics.visibleFrame.maxY, 60)
        )
        let contentTopInset = max(hasNotch ? notchHeight : fallbackTopInset, menuBarHeight)
        let maximumWidth = max(200, screen.width - screenEdgeMargin * 2)

        var expandedWidth = max(
            expandedContentWidth,
            hasNotch ? notchWidth + notchContentWidthBonus : fallbackMinimumExpandedWidth
        )
        expandedWidth = min(expandedWidth, maximumWidth)

        let desiredHeight = contentTopInset + max(expandedContentHeight, 120)
        let expandedHeight = min(desiredHeight, max(140, screen.height - 40))

        let expandedX = clamp(
            screen.midX - expandedWidth / 2,
            lower: screen.minX + screenEdgeMargin,
            upper: screen.maxX - screenEdgeMargin - expandedWidth
        )
        let expandedFrame = CGRect(
            x: expandedX,
            y: screen.maxY - expandedHeight,
            width: expandedWidth,
            height: expandedHeight
        )

        let collapsedFrame: CGRect
        if hasNotch {
            collapsedFrame = notchFrame
        } else {
            let width = min(220, screen.width * 0.3)
            collapsedFrame = CGRect(
                x: screen.midX - width / 2,
                y: screen.maxY - fallbackCollapsedHeight,
                width: width,
                height: fallbackCollapsedHeight
            )
        }

        let hoverWidth = max(collapsedFrame.width, 180)
        let hoverFrame = CGRect(
            x: clamp(
                screen.midX - hoverWidth / 2,
                lower: screen.minX,
                upper: screen.maxX - hoverWidth
            ),
            y: screen.maxY - hoverStripHeight,
            width: hoverWidth,
            height: hoverStripHeight
        )

        return NotchLayout(
            hasPhysicalNotch: hasNotch,
            notchFrame: notchFrame,
            collapsedFrame: collapsedFrame,
            expandedFrame: expandedFrame,
            hoverStripFrame: hoverFrame,
            contentTopInset: contentTopInset,
            cornerRadius: hasNotch ? 18 : 16
        )
    }

    // MARK: - Detection

    private static func detectPhysicalNotch(_ metrics: ScreenMetrics) -> Bool {
        guard let left = metrics.auxiliaryTopLeftArea,
              let right = metrics.auxiliaryTopRightArea
        else { return false }

        let width = metrics.frame.width - left.width - right.width
        return width >= 60 && width <= metrics.frame.width * 0.6
    }

    private static func computedNotchWidth(_ metrics: ScreenMetrics) -> CGFloat {
        guard let left = metrics.auxiliaryTopLeftArea,
              let right = metrics.auxiliaryTopRightArea
        else { return 0 }
        return max(0, metrics.frame.width - left.width - right.width)
    }

    private static func clamp(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
        guard upper >= lower else { return lower }
        return Swift.min(Swift.max(value, lower), upper)
    }
}

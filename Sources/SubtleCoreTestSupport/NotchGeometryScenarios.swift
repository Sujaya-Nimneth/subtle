import CoreGraphics
import Foundation
import SubtleCore

/// Geometry scenarios for the notch overlay. Pure math — no display required.
public enum NotchGeometryScenarios {

    public static func notchLayout() throws {
        let metrics = makeMetrics(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 32,
            leftWidth: 600,
            rightWidth: 600
        )
        let layout = NotchGeometryCalculator.layout(
            for: metrics,
            expandedContentWidth: 520,
            expandedContentHeight: 300
        )

        try expect(layout.hasPhysicalNotch, "auxiliary areas indicate a notch")
        try expectEqual(layout.notchFrame, CGRect(x: 600, y: 950, width: 312, height: 32))
        try expectEqual(layout.collapsedFrame, layout.notchFrame)
        try expectEqual(layout.contentTopInset, 32)
        try expectEqual(layout.expandedFrame, CGRect(x: 496, y: 650, width: 520, height: 332))
        try expectEqual(layout.expandedFrame.maxY, 982, "expanded panel is flush with the screen top")
        try expectEqual(layout.hoverStripFrame, CGRect(x: 600, y: 972, width: 312, height: 10))
        try expectEqual(layout.cornerRadius, 18)
    }

    public static func fallbackLayout() throws {
        let metrics = makeMetrics(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let layout = NotchGeometryCalculator.layout(
            for: metrics,
            expandedContentWidth: 520,
            expandedContentHeight: 300
        )

        try expect(!layout.hasPhysicalNotch)
        try expectEqual(layout.notchFrame, .zero)
        try expectEqual(layout.collapsedFrame, CGRect(x: 850, y: 1074, width: 220, height: 6))
        try expectEqual(layout.contentTopInset, 10)
        try expectEqual(layout.expandedFrame, CGRect(x: 700, y: 770, width: 520, height: 310))
        try expectEqual(layout.hoverStripFrame, CGRect(x: 850, y: 1070, width: 220, height: 10))
        try expectEqual(layout.cornerRadius, 16)
    }

    public static func notchWithoutSafeArea() throws {
        let metrics = makeMetrics(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 0,
            leftWidth: 600,
            rightWidth: 600
        )
        let layout = NotchGeometryCalculator.layout(
            for: metrics,
            expandedContentWidth: 520,
            expandedContentHeight: 300
        )

        try expect(layout.hasPhysicalNotch, "notch is detected from auxiliary areas even with a hidden menu bar")
        try expectEqual(layout.notchFrame.height, NotchGeometryCalculator.fallbackNotchHeight)
        try expectEqual(layout.contentTopInset, NotchGeometryCalculator.fallbackNotchHeight)
    }

    public static func notchHeightIsCapped() throws {
        let metrics = makeMetrics(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 120,
            leftWidth: 600,
            rightWidth: 600
        )
        let layout = NotchGeometryCalculator.layout(
            for: metrics,
            expandedContentWidth: 520,
            expandedContentHeight: 300
        )
        try expectEqual(layout.notchFrame.height, 80)
        try expectEqual(layout.contentTopInset, 80)
    }

    public static func notchWidensForNarrowContent() throws {
        let metrics = makeMetrics(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 32,
            leftWidth: 600,
            rightWidth: 600
        )
        let layout = NotchGeometryCalculator.layout(
            for: metrics,
            expandedContentWidth: 380,
            expandedContentHeight: 300
        )

        // notch 312 + 120 bonus = 432
        try expectEqual(layout.expandedFrame.width, 432)
        try expectEqual(layout.expandedFrame.minX, 540)
    }

    public static func narrowScreenClampsWidthAndHeight() throws {
        let metrics = makeMetrics(frame: CGRect(x: 0, y: 0, width: 400, height: 700))
        let layout = NotchGeometryCalculator.layout(
            for: metrics,
            expandedContentWidth: 520,
            expandedContentHeight: 600
        )

        try expectEqual(layout.expandedFrame.width, 376)
        try expectEqual(layout.expandedFrame.minX, 12)
        try expectEqual(layout.expandedFrame.height, 610)
        try expectEqual(layout.expandedFrame.maxY, 700)
    }

    public static func heightClampsOnShortScreen() throws {
        let metrics = makeMetrics(frame: CGRect(x: 0, y: 0, width: 1920, height: 300))
        let layout = NotchGeometryCalculator.layout(
            for: metrics,
            expandedContentWidth: 520,
            expandedContentHeight: 800
        )

        try expectEqual(layout.expandedFrame.height, 260)
        try expectEqual(layout.expandedFrame.minY, 40)
    }

    public static func secondaryScreenUsesGlobalOrigin() throws {
        let metrics = makeMetrics(frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080))
        let layout = NotchGeometryCalculator.layout(
            for: metrics,
            expandedContentWidth: 520,
            expandedContentHeight: 300
        )

        try expectEqual(layout.expandedFrame.minX, 2212)
        try expectEqual(layout.expandedFrame.maxY, 1080)
    }

    public static func invalidAuxiliaryAreasFallBack() throws {
        let metrics = makeMetrics(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 32,
            leftWidth: 900,
            rightWidth: 900
        )
        let layout = NotchGeometryCalculator.layout(
            for: metrics,
            expandedContentWidth: 520,
            expandedContentHeight: 300
        )

        try expect(!layout.hasPhysicalNotch, "impossible notch widths must fall back to the pill")
        try expectEqual(layout.collapsedFrame.height, NotchGeometryCalculator.fallbackCollapsedHeight)
    }

    public static func veryNarrowScreenKeepsOverlayOnScreen() throws {
        let metrics = makeMetrics(frame: CGRect(x: 0, y: 0, width: 300, height: 700))
        let layout = NotchGeometryCalculator.layout(
            for: metrics,
            expandedContentWidth: 520,
            expandedContentHeight: 300
        )

        try expectEqual(layout.expandedFrame.width, 276)
        try expectEqual(layout.expandedFrame.minX, 12)
        try expectEqual(layout.collapsedFrame.width, 90)
        try expectEqual(layout.hoverStripFrame.width, 180)
    }

    public static func menuBarHeightWinsOverNotchInset() throws {
        let metrics = ScreenMetrics(
            frame: CGRect(x: 0, y: 0, width: 1470, height: 956),
            visibleFrame: CGRect(x: 0, y: 48, width: 1470, height: 874),
            safeAreaTop: 32,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 924, width: 645.5, height: 32),
            auxiliaryTopRightArea: CGRect(x: 824.5, y: 924, width: 645.5, height: 32),
            displayID: 1,
            name: "Test Display"
        )
        let layout = NotchGeometryCalculator.layout(
            for: metrics,
            expandedContentWidth: 520,
            expandedContentHeight: 300
        )

        try expect(layout.hasPhysicalNotch)
        try expectEqual(layout.notchFrame, CGRect(x: 645.5, y: 924, width: 179, height: 32))
        // The menu bar is 34 pt tall, so content starts below it rather than
        // under the 32 pt notch inset.
        try expectEqual(layout.contentTopInset, 34)
        try expectEqual(layout.expandedFrame.height, 334)
        try expectEqual(layout.expandedFrame.minY, 622)
    }

    // MARK: - Helpers

    private static func makeMetrics(
        frame: CGRect,
        safeAreaTop: CGFloat = 0,
        leftWidth: CGFloat? = nil,
        rightWidth: CGFloat? = nil
    ) -> ScreenMetrics {
        let notchHeight = max(safeAreaTop, NotchGeometryCalculator.fallbackNotchHeight)
        let left = leftWidth.map {
            CGRect(x: frame.minX, y: frame.maxY - notchHeight, width: $0, height: notchHeight)
        }
        let right = rightWidth.map {
            CGRect(x: frame.maxX - $0, y: frame.maxY - notchHeight, width: $0, height: notchHeight)
        }

        return ScreenMetrics(
            frame: frame,
            visibleFrame: frame,
            safeAreaTop: safeAreaTop,
            auxiliaryTopLeftArea: left,
            auxiliaryTopRightArea: right,
            displayID: 1,
            name: "Test Display"
        )
    }
}

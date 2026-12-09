#if canImport(XCTest)
import XCTest
import SubtleCoreTestSupport

final class GeometryXCTests: XCTestCase {

    func testNotchLayout() throws {
        try NotchGeometryScenarios.notchLayout()
    }

    func testFallbackLayout() throws {
        try NotchGeometryScenarios.fallbackLayout()
    }

    func testNotchWithoutSafeArea() throws {
        try NotchGeometryScenarios.notchWithoutSafeArea()
    }

    func testNotchHeightIsCapped() throws {
        try NotchGeometryScenarios.notchHeightIsCapped()
    }

    func testNotchWidensForNarrowContent() throws {
        try NotchGeometryScenarios.notchWidensForNarrowContent()
    }

    func testNarrowScreenClampsWidthAndHeight() throws {
        try NotchGeometryScenarios.narrowScreenClampsWidthAndHeight()
    }

    func testHeightClampsOnShortScreen() throws {
        try NotchGeometryScenarios.heightClampsOnShortScreen()
    }

    func testSecondaryScreenUsesGlobalOrigin() throws {
        try NotchGeometryScenarios.secondaryScreenUsesGlobalOrigin()
    }

    func testInvalidAuxiliaryAreasFallBack() throws {
        try NotchGeometryScenarios.invalidAuxiliaryAreasFallBack()
    }

    func testVeryNarrowScreenKeepsOverlayOnScreen() throws {
        try NotchGeometryScenarios.veryNarrowScreenKeepsOverlayOnScreen()
    }

    func testMenuBarHeightWinsOverNotchInset() throws {
        try NotchGeometryScenarios.menuBarHeightWinsOverNotchInset()
    }
}
#endif

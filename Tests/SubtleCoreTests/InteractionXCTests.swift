#if canImport(XCTest)
import XCTest
import SubtleCoreTestSupport

final class InteractionXCTests: XCTestCase {

    func testSmoothScrollConverges() throws {
        try InteractionScenarios.smoothScrollConverges()
    }

    func testSmoothScrollSnaps() throws {
        try InteractionScenarios.smoothScrollSnaps()
    }

    func testSmoothScrollResponsiveness() throws {
        try InteractionScenarios.smoothScrollResponsiveness()
    }

    func testSmoothScrollClampsDelta() throws {
        try InteractionScenarios.smoothScrollClampsDelta()
    }

    func testAutoAdvanceAccumulatesWords() throws {
        try InteractionScenarios.autoAdvanceAccumulatesWords()
    }

    func testAutoAdvanceIgnoresInactiveTime() throws {
        try InteractionScenarios.autoAdvanceIgnoresInactiveTime()
    }

    func testAutoAdvanceCarriesRemainder() throws {
        try InteractionScenarios.autoAdvanceCarriesRemainder()
    }

    func testAutoAdvanceClampsLongStalls() throws {
        try InteractionScenarios.autoAdvanceClampsLongStalls()
    }

    func testAutoAdvanceZeroWPM() throws {
        try InteractionScenarios.autoAdvanceZeroWPM()
    }
}
#endif

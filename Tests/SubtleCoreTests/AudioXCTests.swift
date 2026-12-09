#if canImport(XCTest)
import XCTest
import SubtleCoreTestSupport

final class AudioXCTests: XCTestCase {

    func testVADDetectsSpeechAndSilence() throws {
        try AudioScenarios.vadDetectsSpeechAndSilence()
    }

    func testVADSensitivityChangesThreshold() throws {
        try AudioScenarios.vadSensitivityChangesThreshold()
    }

    func testVADSmoothsLevelAndResets() throws {
        try AudioScenarios.vadSmoothsLevelAndResets()
    }

    func testTranscriptMergeRemovesOverlap() throws {
        try AudioScenarios.transcriptMergeRemovesOverlap()
    }

    func testTranscriptAssemblerTracksSessions() throws {
        try AudioScenarios.transcriptAssemblerTracksSessions()
    }

    func testRolloverPlannerUsesAgeAndPauses() throws {
        try AudioScenarios.rolloverPlannerUsesAgeAndPauses()
    }

    func testRolloverPolicyIsConfigurable() throws {
        try AudioScenarios.rolloverPolicyIsConfigurable()
    }

    func testRolloverDefaultsStayInSafeWindow() throws {
        try AudioScenarios.rolloverDefaultsStayInSafeWindow()
    }
}
#endif

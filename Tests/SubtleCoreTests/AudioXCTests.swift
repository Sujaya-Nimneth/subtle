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

    func testPCMRootMeanSquareHandlesFormats() throws {
        try AudioScenarios.pcmRootMeanSquareHandlesFormats()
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

    func testTranscriptAssemblerHandsOffOverlapTail() throws {
        try AudioScenarios.transcriptAssemblerHandsOffOverlapTail()
    }

    func testTranscriptAssemblerClearsPendingTail() throws {
        try AudioScenarios.transcriptAssemblerClearsPendingTail()
    }

    func testExtendedTranscript() throws {
        try AudioScenarios.extendedTranscript()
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

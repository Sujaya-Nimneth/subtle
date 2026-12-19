#if canImport(XCTest)
import XCTest
import SubtleCoreTestSupport

/// XCTest mirror of the alignment scenarios.
final class ScriptAlignmentXCTests: XCTestCase {

    // Fuzzy matcher

    func testComputesLevenshteinDistance() throws {
        try AlignmentScenarios.computesLevenshteinDistance()
    }

    func testComputesSoundexCodes() throws {
        try AlignmentScenarios.computesSoundexCodes()
    }

    func testScoresSimilarity() throws {
        try AlignmentScenarios.scoresSimilarity()
    }

    // Normal reading

    func testFollowsNormalReading() throws {
        try AlignmentScenarios.followsNormalReading()
    }

    func testHandlesPartialStreamingWords() throws {
        try AlignmentScenarios.handlesPartialStreamingWords()
    }

    func testHandlesRepeatedWordsAndStutters() throws {
        try AlignmentScenarios.handlesRepeatedWordsAndStutters()
    }

    func testIgnoresFillerWords() throws {
        try AlignmentScenarios.ignoresFillerWords()
    }

    func testMatchesFillerThatIsInTheScript() throws {
        try AlignmentScenarios.matchesFillerThatIsInTheScript()
    }

    func testHandlesRepeatedScriptWords() throws {
        try AlignmentScenarios.handlesRepeatedScriptWords()
    }

    // Jumps and anti-jump guardrails

    func testJumpsOverSkippedSentenceOnUniqueWord() throws {
        try AlignmentScenarios.jumpsOverSkippedSentenceOnUniqueWord()
    }

    func testGuardsJumpUntilSequentiallyConfirmed() throws {
        try AlignmentScenarios.guardsJumpUntilSequentiallyConfirmed()
    }

    func testCancelsGuardedJumpWhenSpeakerContinues() throws {
        try AlignmentScenarios.cancelsGuardedJumpWhenSpeakerContinues()
    }

    func testStopWordsCannotJumpAlone() throws {
        try AlignmentScenarios.stopWordsCannotJumpAlone()
    }

    func testSmallStopWordSkipsAreAlsoGuarded() throws {
        try AlignmentScenarios.smallStopWordSkipsAreAlsoGuarded()
    }

    func testAllowsSmallContentWordSkip() throws {
        try AlignmentScenarios.allowsSmallContentWordSkip()
    }

    func testNeverMovesCursorBackward() throws {
        try AlignmentScenarios.neverMovesCursorBackward()
    }

    // Ad-libbing

    func testHoldsDuringAdLibAndRelocks() throws {
        try AlignmentScenarios.holdsDuringAdLibAndRelocks()
    }

    // Recognition quirks

    func testMatchesHomophones() throws {
        try AlignmentScenarios.matchesHomophones()
    }

    func testMatchesMisheardSuffixes() throws {
        try AlignmentScenarios.matchesMisheardSuffixes()
    }

    func testAlignsSpokenNumbersAndCurrency() throws {
        try AlignmentScenarios.alignsSpokenNumbersAndCurrency()
    }

    func testSkipsNonSpokenCues() throws {
        try AlignmentScenarios.skipsNonSpokenCues()
    }

    // Transcript tokenization

    func testTokenizesTranscriptsLikeScripts() throws {
        try AlignmentScenarios.tokenizesTranscriptsLikeScripts()
    }

    func testKeepsMeridiemTimesTogetherInTranscripts() throws {
        try AlignmentScenarios.keepsMeridiemTimesTogetherInTranscripts()
    }

    // Session rollover

    func testPreservesCursorAcrossRecognitionRollover() throws {
        try AlignmentScenarios.preservesCursorAcrossRecognitionRollover()
    }

    func testEmptyTranscriptStartsAFreshSession() throws {
        try AlignmentScenarios.emptyTranscriptStartsAFreshSession()
    }

    func testRevisionsDoNotDoubleAdvance() throws {
        try AlignmentScenarios.revisionsDoNotDoubleAdvance()
    }

    func testPunctuationRevisionsDoNotReplay() throws {
        try AlignmentScenarios.punctuationRevisionsDoNotReplay()
    }

    func testDeepRevisionDoesNotReplayTranscript() throws {
        try AlignmentScenarios.deepRevisionDoesNotReplayTranscript()
    }

    // Manual control and edge cases

    func testSynchronizeTranscriptSkipsOldSpeech() throws {
        try AlignmentScenarios.synchronizeTranscriptSkipsOldSpeech()
    }

    func testResetsAndNudges() throws {
        try AlignmentScenarios.resetsAndNudges()
    }

    func testHandlesEmptyScript() throws {
        try AlignmentScenarios.handlesEmptyScript()
    }

    func testIgnoresWordsAfterTheEnd() throws {
        try AlignmentScenarios.ignoresWordsAfterTheEnd()
    }

    func testClampsManualCursor() throws {
        try AlignmentScenarios.clampsManualCursor()
    }

    func testUnicodeRevisions() throws {
        try AlignmentScenarios.unicodeRevisions()
    }
}
#endif

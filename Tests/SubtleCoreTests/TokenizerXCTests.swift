#if canImport(XCTest)
import XCTest
import SubtleCoreTestSupport

/// XCTest mirror of the tokenizer scenarios.
///
/// The scenario bodies are shared with the Swift Testing bridge, so behavior
/// is identical regardless of which framework runs them. XCTest is used by
/// Xcode and the CI workflow; Swift Testing keeps `swift test` working on
/// machines with only the Command Line Tools installed.
final class ScriptTokenizerXCTests: XCTestCase {

    func testTokenizesPlainText() throws {
        try TokenizerScenarios.tokenizesPlainText()
    }

    func testNormalizesCaseDiacriticsAndPunctuation() throws {
        try TokenizerScenarios.normalizesCaseDiacriticsAndPunctuation()
    }

    func testHandlesHyphenatedAndSlashedWords() throws {
        try TokenizerScenarios.handlesHyphenatedAndSlashedWords()
    }

    func testPreservesApostrophesInsideWords() throws {
        try TokenizerScenarios.preservesApostrophesInsideWords()
    }

    func testHandlesEmptyAndWhitespaceScripts() throws {
        try TokenizerScenarios.handlesEmptyAndWhitespaceScripts()
    }

    func testExcludesStageDirections() throws {
        try TokenizerScenarios.excludesStageDirections()
    }

    func testAcceptsLowercaseKnownCues() throws {
        try TokenizerScenarios.acceptsLowercaseKnownCues()
    }

    func testExcludesLineComments() throws {
        try TokenizerScenarios.excludesLineComments()
    }

    func testDoesNotTreatURLsAsComments() throws {
        try TokenizerScenarios.doesNotTreatURLsAsComments()
    }

    func testRecognizesCommentsAfterURLs() throws {
        try TokenizerScenarios.recognizesCommentsAfterURLs()
    }

    func testExcludesMarkdownHeaders() throws {
        try TokenizerScenarios.excludesMarkdownHeaders()
    }

    func testHashWithoutSpaceIsNotAHeader() throws {
        try TokenizerScenarios.hashWithoutSpaceIsNotAHeader()
    }

    func testExpandsNumbers() throws {
        try TokenizerScenarios.expandsNumbers()
    }

    func testExpandsCurrency() throws {
        try TokenizerScenarios.expandsCurrency()
    }

    func testExpandsPercentages() throws {
        try TokenizerScenarios.expandsPercentages()
    }

    func testExpandsOrdinals() throws {
        try TokenizerScenarios.expandsOrdinals()
    }

    func testExpandsTimes() throws {
        try TokenizerScenarios.expandsTimes()
    }

    func testExpandsMeridiemTimesConsistently() throws {
        try TokenizerScenarios.expandsMeridiemTimesConsistently()
    }

    func testExpandsGroupedNumbersAndDecimals() throws {
        try TokenizerScenarios.expandsGroupedNumbersAndDecimals()
    }

    func testExpandsAbbreviations() throws {
        try TokenizerScenarios.expandsAbbreviations()
    }

    func testReusesNumberFormatterAcrossCalls() throws {
        try TokenizerScenarios.reusesNumberFormatterAcrossCalls()
    }

    func testTracksParagraphs() throws {
        try TokenizerScenarios.tracksParagraphs()
    }

    func testPreservesSourceRanges() throws {
        try TokenizerScenarios.preservesSourceRanges()
    }

    func testExpandedTokensShareSourceRange() throws {
        try TokenizerScenarios.expandedTokensShareSourceRange()
    }

    func testMarksStopWordsAndFillers() throws {
        try TokenizerScenarios.marksStopWordsAndFillers()
    }

    func testHandlesUnicodeScriptsWithoutCrashing() throws {
        try TokenizerScenarios.handlesUnicodeScriptsWithoutCrashing()
    }
}
#endif

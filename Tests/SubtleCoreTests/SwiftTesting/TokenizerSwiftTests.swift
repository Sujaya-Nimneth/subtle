import Testing

@Suite("Script tokenizer")
struct ScriptTokenizerSwiftTests {

    @Test func tokenizesPlainText() throws {
        try TokenizerScenarios.tokenizesPlainText()
    }

    @Test func normalizesCaseDiacriticsAndPunctuation() throws {
        try TokenizerScenarios.normalizesCaseDiacriticsAndPunctuation()
    }

    @Test func handlesHyphenatedAndSlashedWords() throws {
        try TokenizerScenarios.handlesHyphenatedAndSlashedWords()
    }

    @Test func preservesApostrophesInsideWords() throws {
        try TokenizerScenarios.preservesApostrophesInsideWords()
    }

    @Test func handlesEmptyAndWhitespaceScripts() throws {
        try TokenizerScenarios.handlesEmptyAndWhitespaceScripts()
    }

    @Test func excludesStageDirections() throws {
        try TokenizerScenarios.excludesStageDirections()
    }

    @Test func acceptsLowercaseKnownCues() throws {
        try TokenizerScenarios.acceptsLowercaseKnownCues()
    }

    @Test func excludesLineComments() throws {
        try TokenizerScenarios.excludesLineComments()
    }

    @Test func doesNotTreatURLsAsComments() throws {
        try TokenizerScenarios.doesNotTreatURLsAsComments()
    }

    @Test func excludesMarkdownHeaders() throws {
        try TokenizerScenarios.excludesMarkdownHeaders()
    }

    @Test func hashWithoutSpaceIsNotAHeader() throws {
        try TokenizerScenarios.hashWithoutSpaceIsNotAHeader()
    }

    @Test func expandsNumbers() throws {
        try TokenizerScenarios.expandsNumbers()
    }

    @Test func expandsCurrency() throws {
        try TokenizerScenarios.expandsCurrency()
    }

    @Test func expandsPercentages() throws {
        try TokenizerScenarios.expandsPercentages()
    }

    @Test func expandsOrdinals() throws {
        try TokenizerScenarios.expandsOrdinals()
    }

    @Test func expandsTimes() throws {
        try TokenizerScenarios.expandsTimes()
    }

    @Test func expandsMeridiemTimesConsistently() throws {
        try TokenizerScenarios.expandsMeridiemTimesConsistently()
    }

    @Test func expandsGroupedNumbersAndDecimals() throws {
        try TokenizerScenarios.expandsGroupedNumbersAndDecimals()
    }

    @Test func expandsAbbreviations() throws {
        try TokenizerScenarios.expandsAbbreviations()
    }

    @Test func tracksParagraphs() throws {
        try TokenizerScenarios.tracksParagraphs()
    }

    @Test func preservesSourceRanges() throws {
        try TokenizerScenarios.preservesSourceRanges()
    }

    @Test func expandedTokensShareSourceRange() throws {
        try TokenizerScenarios.expandedTokensShareSourceRange()
    }

    @Test func marksStopWordsAndFillers() throws {
        try TokenizerScenarios.marksStopWordsAndFillers()
    }

    @Test func handlesUnicodeScriptsWithoutCrashing() throws {
        try TokenizerScenarios.handlesUnicodeScriptsWithoutCrashing()
    }
}

import Foundation
import SubtleCore

/// Behavioral scenarios for `ScriptTokenizer` and its helpers.
///
/// These are deliberately framework-agnostic so the same assertions run under
/// Swift Testing locally and XCTest in Xcode and CI.
public enum TokenizerScenarios {

    public static func tokenize(_ source: String) -> TokenizedScript {
        ScriptTokenizer().tokenize(source)
    }

    public static func texts(_ source: String) -> [String] {
        tokenize(source).tokens.map(\.text)
    }

    // MARK: - Plain text

    public static func tokenizesPlainText() throws {
        let script = tokenize("Hello world, this is Subtle.")
        try expectEqual(script.tokens.map(\.text), ["hello", "world", "this", "is", "subtle"])
        try expectEqual(script.tokens.map(\.paragraphIndex), [0, 0, 0, 0, 0])
        try expect(script.cues.isEmpty, "plain prose should have no cues")
    }

    public static func normalizesCaseDiacriticsAndPunctuation() throws {
        let script = tokenize("Café — naïve résumé…")
        try expectEqual(script.tokens.map(\.text), ["cafe", "naive", "resume"])
    }

    public static func handlesHyphenatedAndSlashedWords() throws {
        try expectEqual(
            texts("state-of-the-art and/or"),
            ["state", "of", "the", "art", "and", "or"]
        )
    }

    public static func preservesApostrophesInsideWords() throws {
        try expectEqual(
            texts("Don't stop; it's working."),
            ["dont", "stop", "its", "working"]
        )
    }

    public static func handlesEmptyAndWhitespaceScripts() throws {
        for source in ["", "   ", "\n\n\t \n"] {
            let script = tokenize(source)
            try expect(script.tokens.isEmpty, "expected no tokens for \(source.debugDescription)")
            try expect(script.cues.isEmpty, "expected no cues for \(source.debugDescription)")
        }
    }

    // MARK: - Cues

    public static func excludesStageDirections() throws {
        let script = tokenize("Welcome [PAUSE] back to the show.")
        try expectEqual(script.tokens.map(\.text), ["welcome", "back", "to", "the", "show"])
        try expectEqual(script.cues.count, 1)
        try expectEqual(script.cues.first?.kind, .stageDirection)
        try expectEqual(script.cues.first?.text, "[PAUSE]")
    }

    public static func acceptsLowercaseKnownCues() throws {
        let script = tokenize("Wait [pause] here.")
        try expectEqual(script.tokens.map(\.text), ["wait", "here"])
        try expectEqual(script.cues.count, 1)
        try expectEqual(script.cues.first?.kind, .stageDirection)
    }

    public static func excludesLineComments() throws {
        let script = tokenize("Hello // this is not spoken\nworld")
        try expectEqual(script.tokens.map(\.text), ["hello", "world"])
        try expectEqual(script.cues.count, 1)
        try expectEqual(script.cues.first?.kind, .comment)
        try expectEqual(script.cues.first?.text, "// this is not spoken")
    }

    public static func doesNotTreatURLsAsComments() throws {
        let script = tokenize("Visit https://example.com now")
        try expect(script.cues.isEmpty, "URL scheme must not start a comment")
        try expectEqual(
            script.tokens.map(\.text),
            ["visit", "https", "example", "com", "now"]
        )
    }

    public static func recognizesCommentsAfterURLs() throws {
        let script = tokenize("Visit https://example.com // not spoken\nDone")
        try expectEqual(
            script.tokens.map(\.text),
            ["visit", "https", "example", "com", "done"]
        )
        try expectEqual(script.cues.count, 1, "the trailing comment should be a cue")
        try expectEqual(script.cues.first?.kind, .comment)
        try expectEqual(script.cues.first?.text, "// not spoken")
    }

    public static func excludesMarkdownHeaders() throws {
        let script = tokenize("# Introduction\nHello world")
        try expectEqual(script.tokens.map(\.text), ["hello", "world"])
        try expectEqual(script.cues.count, 1)
        try expectEqual(script.cues.first?.kind, .header)
        try expectEqual(script.cues.first?.text, "# Introduction")
    }

    public static func hashWithoutSpaceIsNotAHeader() throws {
        let script = tokenize("#NotAHeader")
        try expect(script.cues.isEmpty)
        try expectEqual(script.tokens.map(\.text), ["notaheader"])
    }

    // MARK: - Numbers and symbols

    public static func expandsNumbers() throws {
        try expectEqual(
            texts("In 2026 we shipped 35 features."),
            ["in", "two", "thousand", "twenty", "six", "we", "shipped",
             "thirty", "five", "features"]
        )
    }

    public static func expandsCurrency() throws {
        try expectEqual(texts("It costs $50 today."), ["it", "costs", "fifty", "dollars", "today"])
        try expectEqual(texts("Only $1."), ["only", "one", "dollar"])
        try expectEqual(
            texts("$50.50 exactly"),
            ["fifty", "dollars", "and", "fifty", "cents", "exactly"]
        )
        try expectEqual(texts("$0.99"), ["ninety", "nine", "cents"])
    }

    public static func expandsPercentages() throws {
        try expectEqual(
            texts("Growth was 35%."),
            ["growth", "was", "thirty", "five", "percent"]
        )
    }

    public static func expandsOrdinals() throws {
        try expectEqual(texts("He came 1st."), ["he", "came", "first"])
        try expectEqual(texts("The 22nd time."), ["the", "twenty", "second", "time"])
    }

    public static func expandsTimes() throws {
        try expectEqual(texts("Meet at 9:30."), ["meet", "at", "nine", "thirty"])
        try expectEqual(texts("At 9:00."), ["at", "nine", "oclock"])
    }

    public static func expandsMeridiemTimesConsistently() throws {
        try expectEqual(texts("At 9 PM."), ["at", "nine", "pm"])
        try expectEqual(texts("At 9:00 PM."), ["at", "nine", "pm"])
        try expectEqual(texts("At 9:05 AM."), ["at", "nine", "oh", "five", "am"])
    }

    public static func expandsGroupedNumbersAndDecimals() throws {
        try expectEqual(
            texts("1,250 people"),
            ["one", "thousand", "two", "hundred", "fifty", "people"]
        )
        try expectEqual(
            texts("3.14 exactly"),
            ["three", "point", "one", "four", "exactly"]
        )
        try expectEqual(texts("-3 degrees"), ["minus", "three", "degrees"])
    }

    public static func expandsAbbreviations() throws {
        try expectEqual(texts("Dr. Smith spoke etc."), ["doctor", "smith", "spoke", "et", "cetera"])
        try expectEqual(texts("Q&A session"), ["q", "and", "a", "session"])
    }

    public static func reusesNumberFormatterAcrossCalls() throws {
        let expected = ["one", "thousand", "two", "hundred", "fifty", "dollars"]
        for _ in 0..<100 {
            try expectEqual(NumberExpander.expand("$1,250") ?? [], expected)
        }

        // Script tokenization and live transcripts can expand numbers
        // concurrently; the shared formatter must stay consistent.
        let group = DispatchGroup()
        let lock = NSLock()
        var mismatch = false

        for _ in 0..<8 {
            DispatchQueue.global().async(group: group) {
                for _ in 0..<50 {
                    if NumberExpander.expand("3.14") != ["three", "point", "one", "four"] {
                        lock.lock()
                        mismatch = true
                        lock.unlock()
                    }
                }
            }
        }
        group.wait()
        try expect(!mismatch, "concurrent number expansion returned inconsistent words")
    }

    // MARK: - Structure

    public static func tracksParagraphs() throws {
        let script = tokenize("one two\n\nthree four")
        try expectEqual(script.tokens.map(\.text), ["one", "two", "three", "four"])
        try expectEqual(script.tokens.map(\.paragraphIndex), [0, 0, 1, 1])
    }

    public static func preservesSourceRanges() throws {
        let source = "Hello, $50 world! # Heading\nNext // note"
        let script = tokenize(source)
        let ns = source as NSString

        for token in script.tokens {
            try expect(token.sourceRange.location >= 0, "negative token location")
            try expect(
                NSMaxRange(token.sourceRange) <= ns.length,
                "token range exceeds source length"
            )
            let text = ns.substring(with: token.sourceRange)
            try expect(
                !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                "token range should cover visible text"
            )
        }

        for cue in script.cues {
            try expect(
                NSMaxRange(cue.range) <= ns.length,
                "cue range exceeds source length"
            )
            try expectEqual(ns.substring(with: cue.range), cue.text, "cue text")
        }
    }

    public static func expandedTokensShareSourceRange() throws {
        let script = tokenize("$50")
        try expectEqual(script.tokens.count, 2)
        try expectEqual(script.tokens[0].sourceRange, script.tokens[1].sourceRange)
        try expect(script.tokens.allSatisfy(\.isExpanded), "currency tokens are expanded")
    }

    public static func marksStopWordsAndFillers() throws {
        let script = tokenize("the like")
        try expectEqual(script.tokens.count, 2)
        try expect(script.tokens[0].isStopWord, "the should be a stop word")
        try expect(!script.tokens[0].isFiller, "the is not a filler")
        try expect(script.tokens[1].isFiller, "like should be a filler")
        try expect(!script.tokens[1].isStopWord, "like is not a stop word")
    }

    public static func handlesUnicodeScriptsWithoutCrashing() throws {
        let script = tokenize("日本語 — español — 🙂 done")
        try expect(script.tokens.contains(where: { $0.text == "done" }))
        try expect(script.tokens.allSatisfy { !$0.text.isEmpty })
    }
}

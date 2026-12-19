import Foundation
import SubtleCore

/// Behavioral scenarios for `ScriptAlignmentEngine` and `FuzzyMatcher`.
public enum AlignmentScenarios {
    public static func unicodeRevisions() throws {
        let text = "🎤 Café [PAUSE] alpha bravo charlie delta"
        let script = ScriptTokenizer().tokenize(text)
        let range = script.tokens.first { $0.text == "cafe" }?.sourceRange
        try expectEqual(range?.location, "🎤 ".utf16.count)
        try expectEqual(range?.length, "Café".utf16.count)
        let engine = ScriptAlignmentEngine(script: script)
        var previous = 0
        for words in ["café", "Cafe, alpha", "CAFÉ alpha bravo", "cafe alpha",
                      "cafe alpha bravo charlie", "Café alpha bravo charlie delta"] {
            let cursor = engine.feedTranscript(words).cursorIndex
            try expect(cursor >= previous && cursor <= script.wordCount)
            previous = cursor
        }
        try expect(engine.isFinished)
    }

    public static func makeEngine(
        _ source: String,
        configuration: AlignmentConfiguration = AlignmentConfiguration()
    ) -> ScriptAlignmentEngine {
        let script = ScriptTokenizer().tokenize(source)
        return ScriptAlignmentEngine(script: script, configuration: configuration)
    }

    public static func words(_ text: String) -> [RecognizedWord] {
        text.split(whereSeparator: { $0.isWhitespace })
            .map { RecognizedWord(text: String($0)) }
    }

    // MARK: - Fuzzy matcher

    public static func computesLevenshteinDistance() throws {
        try expectEqual(FuzzyMatcher.levenshteinDistance("kitten", "sitting"), 3)
        try expectEqual(FuzzyMatcher.levenshteinDistance("", "abc"), 3)
        try expectEqual(FuzzyMatcher.levenshteinDistance("same", "same"), 0)
    }

    public static func computesSoundexCodes() throws {
        try expectEqual(FuzzyMatcher.soundex("Robert"), "R163")
        try expectEqual(FuzzyMatcher.soundex("Rupert"), "R163")
        try expectEqual(FuzzyMatcher.soundex("Ashcraft"), "A261")
        try expectEqual(FuzzyMatcher.soundex("to"), FuzzyMatcher.soundex("two"))
    }

    public static func scoresSimilarity() throws {
        try expectEqual(FuzzyMatcher.similarity("hello", "hello"), 1.0)
        try expect(FuzzyMatcher.similarity("their", "there") >= 0.9, "homophones should score high")
        try expect(FuzzyMatcher.similarity("presentation", "presentations") >= 0.85, "suffix edits")
        try expect(FuzzyMatcher.similarity("presen", "presentation") >= 0.8, "streaming prefix")
        try expect(FuzzyMatcher.similarity("cat", "elephant") < 0.5, "unrelated words")
    }

    // MARK: - Normal reading

    public static func followsNormalReading() throws {
        let engine = makeEngine("the quick brown fox jumps over the lazy dog")
        let update = engine.process(words("the quick brown fox jumps over the lazy dog"))
        try expectEqual(update.cursorIndex, 9)
        try expectEqual(update.state, .finished)
        try expect(update.didAdvance, "normal reading should advance")
        try expect(!update.didJump, "normal reading is not a jump")
        try expect(update.confidence > 0.9, "exact reading should be confident")
    }

    public static func handlesPartialStreamingWords() throws {
        let engine = makeEngine("the quick brown fox")
        var update = engine.feedTranscript("the quick bro")
        try expectEqual(update.cursorIndex, 3, "partial 'bro' should match 'brown'")

        update = engine.feedTranscript("the quick brown fox")
        try expectEqual(update.cursorIndex, 4)
        try expectEqual(update.state, .finished)
    }

    public static func handlesRepeatedWordsAndStutters() throws {
        let engine = makeEngine("we will go to the market")
        let update = engine.process(words("we we will go to the market"))
        try expectEqual(update.cursorIndex, 6)
        try expectEqual(update.state, .finished)
    }

    public static func ignoresFillerWords() throws {
        let engine = makeEngine("so today we begin")
        let update = engine.process(words("um so uh today like we begin"))
        try expectEqual(update.cursorIndex, 4)
        try expectEqual(update.state, .finished)
    }

    public static func matchesFillerThatIsInTheScript() throws {
        let engine = makeEngine("um hello")
        let update = engine.process(words("um hello"))
        try expectEqual(update.cursorIndex, 2)
        try expectEqual(update.state, .finished)
    }

    public static func handlesRepeatedScriptWords() throws {
        let engine = makeEngine("the cat sat on the mat")
        let update = engine.process(words("the cat sat on the mat"))
        try expectEqual(update.cursorIndex, 6)
        try expectEqual(update.state, .finished)
    }

    // MARK: - Jumps and anti-jump guardrails

    public static func jumpsOverSkippedSentenceOnUniqueWord() throws {
        let engine = makeEngine("one two three four five six seven eight nine ten")
        let update = engine.process(words("one two seven eight nine ten"))
        try expectEqual(update.cursorIndex, 10)
        try expectEqual(update.state, .finished)
        try expect(update.didJump, "skipping four words should be flagged as a jump")
    }

    public static func guardsJumpUntilSequentiallyConfirmed() throws {
        let engine = makeEngine("alpha beta gamma delta epsilon zeta eta theta")

        var update = engine.process(words("alpha beta eta"))
        try expectEqual(update.cursorIndex, 2, "guarded jump must not commit on one token")

        update = engine.process(words("theta"))
        try expectEqual(update.cursorIndex, 8)
        try expectEqual(update.state, .finished)
        try expect(update.didJump, "confirmed skip should be a jump")
    }

    public static func cancelsGuardedJumpWhenSpeakerContinues() throws {
        let engine = makeEngine("alpha beta gamma delta epsilon zeta eta theta")

        var update = engine.process(words("alpha beta eta"))
        try expectEqual(update.cursorIndex, 2)

        update = engine.process(words("gamma"))
        try expectEqual(update.cursorIndex, 3, "resuming at the cursor cancels the jump")
        try expect(!update.didJump)
    }

    public static func stopWordsCannotJumpAlone() throws {
        let engine = makeEngine("start one two three four the end")

        var update = engine.process(words("start"))
        try expectEqual(update.cursorIndex, 1)

        update = engine.process(words("the"))
        try expectEqual(update.cursorIndex, 1, "a distant stop word must not move the cursor")

        update = engine.process(words("end"))
        try expectEqual(update.cursorIndex, 7)
        try expectEqual(update.state, .finished)
    }

    public static func smallStopWordSkipsAreAlsoGuarded() throws {
        let engine = makeEngine("start one two the end")

        var update = engine.process(words("start the"))
        try expectEqual(update.cursorIndex, 1, "small stop-word skip still needs confirmation")

        update = engine.process(words("end"))
        try expectEqual(update.cursorIndex, 5)
    }

    public static func allowsSmallContentWordSkip() throws {
        let engine = makeEngine("go to the store now")
        let update = engine.process(words("go to store now"))
        try expectEqual(update.cursorIndex, 5)
        try expectEqual(update.state, .finished)
    }

    public static func neverMovesCursorBackward() throws {
        let engine = makeEngine("alpha beta gamma")
        var update = engine.process(words("alpha beta"))
        try expectEqual(update.cursorIndex, 2)

        update = engine.process(words("alpha"))
        try expectEqual(update.cursorIndex, 2, "repeat must not rewind the cursor")
    }

    // MARK: - Ad-libbing and recovery

    public static func holdsDuringAdLibAndRelocks() throws {
        let engine = makeEngine("welcome everyone to the show")

        var update = engine.process(words("so today i want to discuss something else"))
        try expectEqual(update.cursorIndex, 0)
        try expectEqual(update.state, .holding, "six misses should enter hold state")

        update = engine.process(words("welcome everyone to the show"))
        try expectEqual(update.cursorIndex, 5)
        try expectEqual(update.state, .finished, "returning to the script should re-lock")
    }

    // MARK: - Recognition quirks

    public static func matchesHomophones() throws {
        let engine = makeEngine("their house is over there")
        let update = engine.process(words("there house is over their"))
        try expectEqual(update.cursorIndex, 5)
        try expectEqual(update.state, .finished)
    }

    public static func matchesMisheardSuffixes() throws {
        let engine = makeEngine("the presentation is ready")
        let update = engine.process(words("the presentations is ready"))
        try expectEqual(update.cursorIndex, 4)
        try expectEqual(update.state, .finished)
    }

    public static func alignsSpokenNumbersAndCurrency() throws {
        var engine = makeEngine("we have 50 apples")
        var update = engine.process(words("we have fifty apples"))
        try expectEqual(update.cursorIndex, 4)
        try expectEqual(update.state, .finished)

        engine = makeEngine("it costs $50 today")
        update = engine.process(words("it costs fifty dollars today"))
        try expectEqual(update.cursorIndex, 5)
        try expectEqual(update.state, .finished)
    }

    public static func skipsNonSpokenCues() throws {
        let engine = makeEngine("hello [PAUSE] world")
        let update = engine.process(words("hello world"))
        try expectEqual(update.cursorIndex, 2)
        try expectEqual(update.state, .finished)
    }

    // MARK: - Transcript tokenization

    public static func tokenizesTranscriptsLikeScripts() throws {
        let engine = makeEngine("state-of-the-art and/or Q&A")
        let update = engine.feedTranscript("state-of-the-art and/or Q&A")
        try expectEqual(update.cursorIndex, 9)
        try expectEqual(update.state, .finished)
    }

    public static func keepsMeridiemTimesTogetherInTranscripts() throws {
        let engine = makeEngine("the meeting is at 9:00 PM today")
        let update = engine.feedTranscript("the meeting is at 9:00 PM today")
        try expectEqual(update.cursorIndex, 7)
        try expectEqual(update.state, .finished)
    }

    // MARK: - Session rollover

    public static func preservesCursorAcrossRecognitionRollover() throws {
        let source = "one two three four five six seven eight nine ten eleven twelve"
        let engine = makeEngine(source)

        var update = engine.process(words("one two three four five six"))
        try expectEqual(update.cursorIndex, 6)

        engine.beginNewRecognitionSession()
        try expectEqual(engine.cursorIndex, 6, "rollover must preserve the cursor")

        // A new recognition request often repeats a couple of words at the
        // boundary; they should match behind the cursor without regressing.
        update = engine.process(words("five six seven eight nine ten eleven twelve"))
        try expectEqual(update.cursorIndex, 12)
        try expectEqual(update.state, .finished)
    }

    public static func emptyTranscriptStartsAFreshSession() throws {
        let engine = makeEngine("one two three four five")
        _ = engine.feedTranscript("one two")
        _ = engine.feedTranscript("")
        let update = engine.feedTranscript("three four five")
        try expectEqual(update.cursorIndex, 5)
        try expectEqual(update.state, .finished)
    }

    public static func revisionsDoNotDoubleAdvance() throws {
        let engine = makeEngine("hello wonderful world")
        var update = engine.feedTranscript("hello wonder")
        try expectEqual(update.cursorIndex, 2)

        update = engine.feedTranscript("hello wonderful world")
        try expectEqual(update.cursorIndex, 3)
        try expectEqual(update.state, .finished)
    }

    public static func punctuationRevisionsDoNotReplay() throws {
        let engine = makeEngine("hello wonderful world")
        var update = engine.feedTranscript("hello wonderful")
        try expectEqual(update.cursorIndex, 2)

        // Apple's recognizer retroactively adds punctuation and
        // capitalization to words it has already reported.
        update = engine.feedTranscript("Hello, wonderful world!")
        try expectEqual(update.cursorIndex, 3)
        try expectEqual(update.state, .finished)
        try expect(!update.didJump, "punctuation-only revisions must not jump")
    }

    public static func deepRevisionDoesNotReplayTranscript() throws {
        let scriptWords = (1...30).map { "token\($0)" }
        let configuration = AlignmentConfiguration(lookbehind: 0)
        let engine = makeEngine(
            scriptWords.joined(separator: " "),
            configuration: configuration
        )

        var transcriptWords = Array(scriptWords.prefix(20))
        var update = engine.feedTranscript(transcriptWords.joined(separator: " "))
        try expectEqual(update.cursorIndex, 20)

        // Revise an early, already-read word and append five off-script
        // words. Only the appended words may be processed; replaying the
        // revised middle would accumulate a long miss streak.
        transcriptWords[2] = "revision"
        transcriptWords += ["extra", "banana", "orange", "purple", "silver"]
        update = engine.feedTranscript(transcriptWords.joined(separator: " "))

        try expectEqual(update.cursorIndex, 20, "revised middle must not move the cursor")
        try expectEqual(update.consecutiveMisses, 5, "only appended words should be processed")
        try expectEqual(
            update.state,
            .listening,
            "replaying the revised tail would trigger a false hold"
        )
    }

    // MARK: - Manual control and edge cases

    public static func synchronizeTranscriptSkipsOldSpeech() throws {
        let engine = makeEngine("one two three four five")
        _ = engine.feedTranscript("one two three")

        engine.reset()
        engine.synchronizeTranscript("one two three")

        let update = engine.feedTranscript("one two three five")
        try expectEqual(
            update.cursorIndex,
            0,
            "old speech must not be replayed against a fresh cursor"
        )
    }

    public static func resetsAndNudges() throws {
        let engine = makeEngine("one two three four five")
        let update = engine.process(words("one two three"))
        try expectEqual(update.cursorIndex, 3)

        engine.nudge(by: 1)
        try expectEqual(engine.cursorIndex, 4)

        engine.reset()
        try expectEqual(engine.cursorIndex, 0)
        try expectEqual(engine.state, .idle)
    }

    public static func handlesEmptyScript() throws {
        let script = ScriptTokenizer().tokenize("")
        let engine = ScriptAlignmentEngine(script: script)
        try expectEqual(engine.state, .finished)

        let update = engine.process(words("hello"))
        try expectEqual(update.cursorIndex, 0)
        try expectEqual(update.state, .finished)
    }

    public static func ignoresWordsAfterTheEnd() throws {
        let engine = makeEngine("hello world")
        var update = engine.process(words("hello world"))
        try expectEqual(update.cursorIndex, 2)

        update = engine.process(words("again"))
        try expectEqual(update.cursorIndex, 2)
        try expectEqual(update.state, .finished)
    }

    public static func clampsManualCursor() throws {
        let engine = makeEngine("one two three")
        engine.setCursor(to: 99)
        try expectEqual(engine.cursorIndex, 3)
        try expectEqual(engine.state, .finished)

        engine.setCursor(to: -5)
        try expectEqual(engine.cursorIndex, 0)
    }
}

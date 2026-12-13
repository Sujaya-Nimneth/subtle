import Foundation

/// Tunable alignment behavior. Defaults follow the product specification:
/// a 5-word lookbehind, a 28-word lookahead, and confirmation before big jumps.
public struct AlignmentConfiguration: Equatable, Sendable {
    /// How far behind the cursor to look for repeats and stutters.
    public var lookbehind: Int
    /// How far ahead to look for skipped phrases.
    public var lookahead: Int
    /// Minimum similarity for a word to count as a match.
    public var matchThreshold: Double
    /// Jumps of this many words or fewer may commit without confirmation
    /// (unless the matched word is a stop word).
    public var maxSmallJump: Int
    /// Sequential matching words required to confirm a guarded jump.
    public var requiredConfirmations: Int
    /// Consecutive unmatched words before the engine enters the ad-lib hold state.
    public var holdAfterMisses: Int
    /// Minimum length for a unique word to be considered high-salience.
    public var highSalienceMinLength: Int
    /// How many already-processed words may be replayed when the recognizer
    /// revises text near the tail. A revision deeper than this is treated as
    /// a correction to speech that was already aligned.
    public var revisionReplayWindow: Int

    public init(
        lookbehind: Int = 5,
        lookahead: Int = 28,
        matchThreshold: Double = 0.72,
        maxSmallJump: Int = 3,
        requiredConfirmations: Int = 2,
        holdAfterMisses: Int = 6,
        highSalienceMinLength: Int = 5,
        revisionReplayWindow: Int = 6
    ) {
        self.lookbehind = lookbehind
        self.lookahead = lookahead
        self.matchThreshold = matchThreshold
        self.maxSmallJump = maxSmallJump
        self.requiredConfirmations = requiredConfirmations
        self.holdAfterMisses = holdAfterMisses
        self.highSalienceMinLength = highSalienceMinLength
        self.revisionReplayWindow = revisionReplayWindow
    }
}

/// Lifecycle of the alignment cursor.
public enum AlignmentState: String, Equatable, Sendable {
    /// No speech processed yet, or the engine was reset.
    case idle
    /// Tracking the speaker.
    case listening
    /// Off-script or paused; the cursor is intentionally held.
    case holding
    /// The end of the script has been reached.
    case finished
}

/// A single recognized word. Timestamps are optional metadata for future use.
public struct RecognizedWord: Equatable, Sendable {
    public let text: String
    public let timestamp: TimeInterval?
    public let duration: TimeInterval?
    public let isFinal: Bool

    public init(
        text: String,
        timestamp: TimeInterval? = nil,
        duration: TimeInterval? = nil,
        isFinal: Bool = false
    ) {
        self.text = text
        self.timestamp = timestamp
        self.duration = duration
        self.isFinal = isFinal
    }
}

/// Result of feeding words into the engine.
public struct AlignmentUpdate: Equatable, Sendable {
    /// Index of the next token to speak. Read tokens are `< cursorIndex`.
    public let cursorIndex: Int
    /// Index of the most recently matched token, if any.
    public let matchedTokenIndex: Int?
    public let state: AlignmentState
    public let didAdvance: Bool
    public let didJump: Bool
    public let confidence: Double
    public let consecutiveMisses: Int

    public init(
        cursorIndex: Int,
        matchedTokenIndex: Int?,
        state: AlignmentState,
        didAdvance: Bool,
        didJump: Bool,
        confidence: Double,
        consecutiveMisses: Int
    ) {
        self.cursorIndex = cursorIndex
        self.matchedTokenIndex = matchedTokenIndex
        self.state = state
        self.didAdvance = didAdvance
        self.didJump = didJump
        self.confidence = confidence
        self.consecutiveMisses = consecutiveMisses
    }
}

/// Aligns a stream of recognized words to a tokenized script.
///
/// The engine is deliberately pure Swift: no audio, no UI, no timers. It can be
/// driven by live partial transcripts, by a scripted test, or by a replay of a
/// recorded talk. Cursor movement is monotonic; repeats and stutters are
/// recognized in the lookbehind without moving backward.
public final class ScriptAlignmentEngine {

    // MARK: - Public state

    public let script: TokenizedScript
    public var configuration: AlignmentConfiguration
    public private(set) var cursorIndex: Int = 0
    public private(set) var lastMatchedIndex: Int?
    public private(set) var state: AlignmentState
    public private(set) var consecutiveMisses: Int = 0

    public var currentToken: ScriptToken? { script.token(at: cursorIndex) }
    public var progress: Double {
        guard !script.tokens.isEmpty else { return 1 }
        return Double(cursorIndex) / Double(script.tokens.count)
    }
    public var isFinished: Bool { cursorIndex >= script.tokens.count }

    // MARK: - Private state

    private struct TranscriptWord: Equatable {
        let raw: String
        /// Canonical words used for matching, matching `ScriptTokenizer`.
        let matchWords: [String]

        /// Stable diff key; punctuation and casing are already normalized.
        var key: String { matchWords.joined(separator: " ") }
    }

    private struct MatchResult {
        var advanced = false
        var jumped = false
        var confidence: Double = 0
    }

    private var pendingJumpTarget: Int?
    private var pendingJumpConfirmations = 0
    private var processedTranscriptWords: [TranscriptWord] = []
    private let tokenFrequency: [String: Int]

    // MARK: - Lifecycle

    public init(script: TokenizedScript, configuration: AlignmentConfiguration = AlignmentConfiguration()) {
        self.script = script
        self.configuration = configuration
        self.state = script.tokens.isEmpty ? .finished : .idle

        var frequency: [String: Int] = [:]
        for token in script.tokens {
            frequency[token.text, default: 0] += 1
        }
        self.tokenFrequency = frequency
    }

    /// Returns to the top of the script and clears all speech state.
    public func reset() {
        cursorIndex = 0
        lastMatchedIndex = nil
        state = script.tokens.isEmpty ? .finished : .idle
        consecutiveMisses = 0
        pendingJumpTarget = nil
        pendingJumpConfirmations = 0
        processedTranscriptWords = []
    }

    /// Called by the speech pipeline when a recognition request is rolled over.
    ///
    /// The script cursor is preserved; only transcript diffing is reset so the
    /// next session's text is processed as fresh speech.
    public func beginNewRecognitionSession() {
        processedTranscriptWords = []
        pendingJumpTarget = nil
        pendingJumpConfirmations = 0
        consecutiveMisses = 0
        if state == .holding {
            state = .listening
        }
    }

    /// Marks an existing transcript as already processed without moving the cursor.
    ///
    /// After a manual reset during a live session, the recognizer's cumulative
    /// transcript still contains everything said before the reset. Synchronizing
    /// prevents those old words from being replayed against the fresh cursor.
    public func synchronizeTranscript(_ transcript: String) {
        processedTranscriptWords = Self.transcriptWords(transcript)
        pendingJumpTarget = nil
        pendingJumpConfirmations = 0
    }

    /// Manual positioning from the UI (reset, nudge, paragraph jump).
    public func setCursor(to index: Int) {
        let clamped = min(max(0, index), script.tokens.count)
        cursorIndex = clamped
        lastMatchedIndex = clamped > 0 ? clamped - 1 : nil
        state = clamped >= script.tokens.count ? .finished : .listening
        consecutiveMisses = 0
        pendingJumpTarget = nil
        pendingJumpConfirmations = 0
    }

    public func nudge(by delta: Int) {
        setCursor(to: cursorIndex + delta)
    }

    // MARK: - Feeding speech

    /// Feeds newly recognized words directly. Useful for tests and for callers
    /// that already manage their own transcript diffing.
    @discardableResult
    public func process(_ words: [RecognizedWord]) -> AlignmentUpdate {
        process(matchWords: words.flatMap { TextNormalizer.matchWords(for: $0.text) })
    }

    /// Feeds already-normalized match words into the matcher.
    private func process(matchWords: [String]) -> AlignmentUpdate {
        var didAdvance = false
        var didJump = false
        var lastConfidence = 0.0

        for matchWord in matchWords {
            guard !matchWord.isEmpty else { continue }

            if TextNormalizer.isFiller(matchWord) {
                // Fillers are ignored unless the script itself contains the
                // filler at the cursor (in which case the speaker is reading it).
                if currentToken?.isFiller == true, currentToken?.text == matchWord {
                    // fall through and match normally
                } else {
                    continue
                }
            }

            if state == .idle {
                state = .listening
            }

            let result = match(matchWord)
            didAdvance = didAdvance || result.advanced
            didJump = didJump || result.jumped
            lastConfidence = result.confidence
        }

        return AlignmentUpdate(
            cursorIndex: cursorIndex,
            matchedTokenIndex: lastMatchedIndex,
            state: state,
            didAdvance: didAdvance,
            didJump: didJump,
            confidence: lastConfidence,
            consecutiveMisses: consecutiveMisses
        )
    }

    /// Feeds a cumulative recognition transcript, processing only the words
    /// that are new or revised since the previous call.
    @discardableResult
    public func feedTranscript(_ transcript: String) -> AlignmentUpdate {
        let words = Self.transcriptWords(transcript)

        if words.isEmpty {
            processedTranscriptWords = []
            return currentUpdate(didAdvance: false, didJump: false, confidence: 0)
        }

        let previousWords = processedTranscriptWords
        let prefixLength = Self.commonPrefixLength(previousWords, words)

        // The recognizer occasionally revises a word deep inside text it has
        // already reported. Replaying from that point would feed dozens of
        // already-read words back into the matcher, producing false misses
        // and jumps. When the revision is far from the tail, treat it as a
        // correction and process only the words appended since the last
        // update.
        let sharedCount = min(previousWords.count, words.count)
        let isDeepRevision = prefixLength < sharedCount
            && previousWords.count - prefixLength > configuration.revisionReplayWindow
        let startIndex = isDeepRevision ? sharedCount : prefixLength

        let newWords = Array(words[startIndex...])
        processedTranscriptWords = words

        guard !newWords.isEmpty else {
            return currentUpdate(didAdvance: false, didJump: false, confidence: 0)
        }

        return process(matchWords: newWords.flatMap(\.matchWords))
    }

    // MARK: - Matching

    private func match(_ word: String) -> MatchResult {
        guard !script.tokens.isEmpty else {
            state = .finished
            return MatchResult()
        }
        guard cursorIndex < script.tokens.count else {
            state = .finished
            return MatchResult()
        }

        // 1. A pending guarded jump is confirmed by sequential matches.
        if let pendingTarget = pendingJumpTarget {
            let confirmationIndex = pendingTarget + pendingJumpConfirmations
            if confirmationIndex < script.tokens.count {
                let score = FuzzyMatcher.similarity(word, script.tokens[confirmationIndex].text)
                if score >= configuration.matchThreshold {
                    pendingJumpConfirmations += 1
                    if pendingJumpConfirmations >= configuration.requiredConfirmations {
                        let jumpDistance = confirmationIndex - cursorIndex
                        commitAdvance(to: confirmationIndex)
                        return MatchResult(
                            advanced: true,
                            jumped: jumpDistance > configuration.maxSmallJump,
                            confidence: score
                        )
                    }
                    return MatchResult(confidence: score)
                }
            }
            // The hypothesis did not hold; evaluate this word normally.
            pendingJumpTarget = nil
            pendingJumpConfirmations = 0
        }

        // 2. The cursor token always wins, which prevents stop words from
        //    dragging the cursor away from the current position.
        if let cursorToken = script.token(at: cursorIndex) {
            let score = FuzzyMatcher.similarity(word, cursorToken.text)
            if score >= configuration.matchThreshold {
                commitAdvance(to: cursorIndex)
                return MatchResult(advanced: true, confidence: score)
            }
        }

        // 3. Repeats and stutters match behind the cursor without moving it.
        let lowerBound = max(0, cursorIndex - configuration.lookbehind)
        if cursorIndex > lowerBound {
            for index in lowerBound..<cursorIndex {
                let score = FuzzyMatcher.similarity(word, script.tokens[index].text)
                if score >= configuration.matchThreshold {
                    consecutiveMisses = 0
                    state = .listening
                    return MatchResult(confidence: score)
                }
            }
        }

        // 4. Search ahead for a skipped phrase.
        let upperBound = min(script.tokens.count - 1, cursorIndex + configuration.lookahead)
        var bestIndex: Int?
        var bestScore = 0.0
        if cursorIndex < upperBound {
            for index in (cursorIndex + 1)...upperBound {
                let score = FuzzyMatcher.similarity(word, script.tokens[index].text)
                if score > bestScore {
                    bestScore = score
                    bestIndex = index
                }
            }
        }

        guard let candidateIndex = bestIndex, bestScore >= configuration.matchThreshold else {
            consecutiveMisses += 1
            if consecutiveMisses >= configuration.holdAfterMisses {
                state = .holding
            }
            return MatchResult()
        }

        let delta = candidateIndex - cursorIndex
        let candidateToken = script.tokens[candidateIndex]

        // Stop words never justify an unconfirmed jump; larger jumps require
        // either a unique, high-salience word or sequential confirmation.
        let needsConfirmation = delta > configuration.maxSmallJump
            || (candidateToken.isStopWord && delta > 0)

        if !needsConfirmation {
            commitAdvance(to: candidateIndex)
            return MatchResult(advanced: true, confidence: bestScore)
        }

        if delta > configuration.maxSmallJump,
           bestScore >= 0.85,
           isHighSalience(candidateIndex) {
            commitAdvance(to: candidateIndex)
            return MatchResult(advanced: true, jumped: true, confidence: bestScore)
        }

        pendingJumpTarget = candidateIndex
        pendingJumpConfirmations = 1
        state = .listening
        return MatchResult(confidence: bestScore)
    }

    private func commitAdvance(to index: Int) {
        cursorIndex = index + 1
        lastMatchedIndex = index
        consecutiveMisses = 0
        pendingJumpTarget = nil
        pendingJumpConfirmations = 0
        state = cursorIndex >= script.tokens.count ? .finished : .listening
    }

    private func isHighSalience(_ index: Int) -> Bool {
        guard let token = script.token(at: index) else { return false }
        return token.text.count >= configuration.highSalienceMinLength
            && !token.isStopWord
            && !token.isFiller
            && tokenFrequency[token.text] == 1
    }

    // MARK: - Transcript diffing

    private func currentUpdate(didAdvance: Bool, didJump: Bool, confidence: Double) -> AlignmentUpdate {
        AlignmentUpdate(
            cursorIndex: cursorIndex,
            matchedTokenIndex: lastMatchedIndex,
            state: state,
            didAdvance: didAdvance,
            didJump: didJump,
            confidence: confidence,
            consecutiveMisses: consecutiveMisses
        )
    }

    /// Splits a live transcript into the same units the script tokenizer
    /// produces: clock times keep their meridiem suffix, and hyphenated,
    /// slashed, and ampersand tokens split into separate match words.
    private static let transcriptChunkRegex = try? NSRegularExpression(
        pattern: #"(?:\d{1,2}(?::\d{2})?(?::\d{2})?[ \t]*(?:a\.?m\.?|p\.?m\.?))|\S+"#,
        options: [.caseInsensitive]
    )

    private static let transcriptWordRegex = try? NSRegularExpression(
        pattern: #"[\p{L}\p{N}]+(?:['’][\p{L}\p{N}]+)*|&|%|\+"#
    )

    private static func transcriptWords(_ transcript: String) -> [TranscriptWord] {
        guard let chunkRegex = transcriptChunkRegex else { return [] }
        let nsTranscript = transcript as NSString
        let chunkMatches = chunkRegex.matches(
            in: transcript,
            options: [],
            range: NSRange(location: 0, length: nsTranscript.length)
        )

        var words: [TranscriptWord] = []

        for chunkMatch in chunkMatches {
            let chunk = nsTranscript.substring(with: chunkMatch.range)

            // Expand numbers, currency, percentages, and times exactly as the
            // script side does. Keeping "9:00 PM" together preserves the
            // meridiem instead of producing "nine oclock" + "pm".
            if let expanded = NumberExpander.expand(chunk), !expanded.isEmpty {
                words.append(TranscriptWord(raw: chunk, matchWords: expanded))
                continue
            }

            guard let wordRegex = transcriptWordRegex else { continue }
            let nsChunk = chunk as NSString
            let wordMatches = wordRegex.matches(
                in: chunk,
                options: [],
                range: NSRange(location: 0, length: nsChunk.length)
            )

            for wordMatch in wordMatches {
                let rawWord = nsChunk.substring(with: wordMatch.range)
                let word: String
                switch rawWord {
                case "&": word = "and"
                case "%": word = "percent"
                case "+": word = "plus"
                default: word = TextNormalizer.normalizeWord(rawWord)
                }

                guard !word.isEmpty else { continue }
                words.append(TranscriptWord(raw: rawWord, matchWords: [word]))
            }
        }

        return words
    }

    private static func commonPrefixLength(_ lhs: [TranscriptWord], _ rhs: [TranscriptWord]) -> Int {
        let limit = min(lhs.count, rhs.count)
        var index = 0
        while index < limit, lhs[index].key == rhs[index].key {
            index += 1
        }
        return index
    }
}

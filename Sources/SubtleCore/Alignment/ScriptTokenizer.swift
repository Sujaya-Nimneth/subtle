import Foundation

/// One spoken word in a script, with an exact source range for highlighting.
///
/// Expanded tokens ("$50" becomes "fifty" + "dollars") intentionally share the
/// same source range so the overlay highlights the whole written amount while
/// either spoken word is active.
public struct ScriptToken: Equatable, Sendable {
    public let index: Int
    /// Canonical form used for matching.
    public let text: String
    /// Human-readable form; expanded tokens carry the spoken word.
    public let display: String
    /// UTF-16 range in the original script string.
    public let sourceRange: NSRange
    /// True when the token came from expanding numbers, currency, etc.
    public let isExpanded: Bool
    /// Index of the blank-line-delimited paragraph this token belongs to.
    public let paragraphIndex: Int
    public let isStopWord: Bool
    public let isFiller: Bool

    public init(
        index: Int,
        text: String,
        display: String,
        sourceRange: NSRange,
        isExpanded: Bool,
        paragraphIndex: Int,
        isStopWord: Bool,
        isFiller: Bool
    ) {
        self.index = index
        self.text = text
        self.display = display
        self.sourceRange = sourceRange
        self.isExpanded = isExpanded
        self.paragraphIndex = paragraphIndex
        self.isStopWord = isStopWord
        self.isFiller = isFiller
    }
}

/// A script split into matchable tokens and non-spoken cues.
public struct TokenizedScript: Equatable, Sendable {
    public let source: String
    public let tokens: [ScriptToken]
    public let cues: [ScriptCue]

    public init(source: String, tokens: [ScriptToken], cues: [ScriptCue]) {
        self.source = source
        self.tokens = tokens
        self.cues = cues
    }

    public var isEmpty: Bool { tokens.isEmpty }
    public var wordCount: Int { tokens.count }

    public func token(at index: Int) -> ScriptToken? {
        guard tokens.indices.contains(index) else { return nil }
        return tokens[index]
    }

    public func sourceRange(forTokenAt index: Int) -> NSRange? {
        token(at: index)?.sourceRange
    }

    /// Index of the first token in a paragraph, useful for paragraph navigation.
    public func firstTokenIndex(inParagraph paragraph: Int) -> Int? {
        tokens.first(where: { $0.paragraphIndex == paragraph })?.index
    }
}

/// Converts a raw script into spoken tokens while preserving source ranges and
/// excluding non-spoken cues.
public struct ScriptTokenizer {

    /// Whitespace-delimited chunks, except that a clock time and its AM/PM
    /// suffix stay together ("9:30 PM") so the meridiem is not lost.
    private static let chunkRegex = try? NSRegularExpression(
        pattern: #"(?:\d{1,2}(?::\d{2})?(?::\d{2})?[ \t]*(?:a\.?m\.?|p\.?m\.?))|\S+"#,
        options: [.caseInsensitive]
    )
    private static let wordRegex = try? NSRegularExpression(
        pattern: #"[\p{L}\p{N}]+(?:['’][\p{L}\p{N}]+)*|&|%|\+"#
    )

    public init() {}

    public func tokenize(_ source: String) -> TokenizedScript {
        let cues = CueParser.parse(source)
        let text = source as NSString

        var tokens: [ScriptToken] = []
        var paragraphIndex = 0
        var previousLineBlank = true
        var hasAnyToken = false
        var lineStart = 0

        while lineStart < text.length {
            var lineEnd = 0
            var contentsEnd = 0
            text.getLineStart(nil, end: &lineEnd, contentsEnd: &contentsEnd,
                              for: NSRange(location: lineStart, length: 0))

            let lineRange = NSRange(location: lineStart, length: contentsEnd - lineStart)
            let line = text.substring(with: lineRange)
            let isBlank = line.trimmingCharacters(in: .whitespaces).isEmpty

            if isBlank {
                previousLineBlank = true
            } else {
                if previousLineBlank && hasAnyToken {
                    paragraphIndex += 1
                }
                previousLineBlank = false

                let added = tokenizeLine(
                    lineRange: lineRange,
                    paragraphIndex: paragraphIndex,
                    text: text,
                    cues: cues,
                    into: &tokens
                )
                if added > 0 { hasAnyToken = true }
            }

            if lineEnd <= lineStart { break }
            lineStart = lineEnd
        }

        return TokenizedScript(source: source, tokens: tokens, cues: cues)
    }

    // MARK: - Line tokenization

    private func tokenizeLine(
        lineRange: NSRange,
        paragraphIndex: Int,
        text: NSString,
        cues: [ScriptCue],
        into tokens: inout [ScriptToken]
    ) -> Int {
        let lineEnd = lineRange.location + lineRange.length
        let lineCues = cues
            .filter { NSIntersectionRange($0.range, lineRange).length > 0 }
            .sorted { $0.range.location < $1.range.location }

        var cursor = lineRange.location
        var added = 0

        for cue in lineCues {
            let cueStart = max(cue.range.location, lineRange.location)
            let cueEnd = min(cue.range.location + cue.range.length, lineEnd)

            if cueStart > cursor {
                added += tokenizeSegment(
                    NSRange(location: cursor, length: cueStart - cursor),
                    paragraphIndex: paragraphIndex,
                    text: text,
                    into: &tokens
                )
            }
            cursor = max(cursor, cueEnd)
        }

        if cursor < lineEnd {
            added += tokenizeSegment(
                NSRange(location: cursor, length: lineEnd - cursor),
                paragraphIndex: paragraphIndex,
                text: text,
                into: &tokens
            )
        }
        return added
    }

    private func tokenizeSegment(
        _ range: NSRange,
        paragraphIndex: Int,
        text: NSString,
        into tokens: inout [ScriptToken]
    ) -> Int {
        guard range.length > 0 else { return 0 }
        let segment = text.substring(with: range) as NSString
        guard let chunkRegex = Self.chunkRegex else { return 0 }

        let matches = chunkRegex.matches(
            in: segment as String,
            options: [],
            range: NSRange(location: 0, length: segment.length)
        )

        var added = 0
        for match in matches {
            let chunkRange = NSRange(
                location: range.location + match.range.location,
                length: match.range.length
            )
            let rawChunk = text.substring(with: chunkRange)
            added += appendTokens(
                rawChunk: rawChunk,
                chunkRange: chunkRange,
                paragraphIndex: paragraphIndex,
                text: text,
                into: &tokens
            )
        }
        return added
    }

    private func appendTokens(
        rawChunk: String,
        chunkRange: NSRange,
        paragraphIndex: Int,
        text: NSString,
        into tokens: inout [ScriptToken]
    ) -> Int {
        // Numbers, currency, percentages, ordinals, times, and abbreviations
        // expand into the words a speaker actually says.
        if let expanded = NumberExpander.expand(rawChunk), !expanded.isEmpty {
            for word in expanded {
                appendToken(
                    word: word,
                    display: word,
                    range: chunkRange,
                    isExpanded: true,
                    paragraphIndex: paragraphIndex,
                    into: &tokens
                )
            }
            return expanded.count
        }

        let chunk = text.substring(with: chunkRange) as NSString
        guard let wordRegex = Self.wordRegex else { return 0 }

        let matches = wordRegex.matches(
            in: chunk as String,
            options: [],
            range: NSRange(location: 0, length: chunk.length)
        )

        var added = 0
        for match in matches {
            let rawWord = chunk.substring(with: match.range)
            let word: String
            switch rawWord {
            case "&": word = "and"
            case "%": word = "percent"
            case "+": word = "plus"
            default: word = TextNormalizer.normalizeWord(rawWord)
            }

            guard !word.isEmpty else { continue }
            let tokenRange = NSRange(
                location: chunkRange.location + match.range.location,
                length: match.range.length
            )
            appendToken(
                word: word,
                display: rawWord,
                range: tokenRange,
                isExpanded: false,
                paragraphIndex: paragraphIndex,
                into: &tokens
            )
            added += 1
        }
        return added
    }

    private func appendToken(
        word: String,
        display: String,
        range: NSRange,
        isExpanded: Bool,
        paragraphIndex: Int,
        into tokens: inout [ScriptToken]
    ) {
        tokens.append(ScriptToken(
            index: tokens.count,
            text: word,
            display: display,
            sourceRange: range,
            isExpanded: isExpanded,
            paragraphIndex: paragraphIndex,
            isStopWord: TextNormalizer.isStopWord(word),
            isFiller: TextNormalizer.isFiller(word)
        ))
    }
}

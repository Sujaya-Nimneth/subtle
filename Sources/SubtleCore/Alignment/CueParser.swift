import Foundation

/// The kind of non-spoken markup found in a script.
public enum CueKind: String, Codable, Sendable, CaseIterable {
    /// Inline stage direction such as `[PAUSE]` or `[NEXT SLIDE]`.
    case stageDirection
    /// A `//` line comment.
    case comment
    /// A Markdown heading such as `# Introduction`.
    case header
}

/// A range of script text that is displayed but never spoken or matched.
public struct ScriptCue: Equatable, Sendable {
    public let kind: CueKind
    /// UTF-16 range in the original script string.
    public let range: NSRange
    public let text: String

    public init(kind: CueKind, range: NSRange, text: String) {
        self.kind = kind
        self.range = range
        self.text = text
    }
}

/// Finds stage directions, comments, and Markdown headings in a script.
///
/// Cue text stays visible in the overlay — speakers still want to see
/// "[PAUSE]" — but it is excluded from the voice-matching token stream.
public enum CueParser {

    /// Bracket contents that are accepted as cues even when written lowercase.
    private static let knownCueWords: Set<String> = [
        "pause", "smile", "laugh", "breathe", "slow down", "speed up",
        "look up", "look down", "next slide", "previous slide", "gesture",
        "point", "emphasize", "wait", "beat", "applause", "question"
    ]

    private static let bracketRegex = try? NSRegularExpression(
        pattern: #"\[([^\]\n]{1,60})\]"#
    )

    private static let uppercaseCueRegex = try? NSRegularExpression(
        pattern: #"^[A-Z0-9][A-Z0-9 _\-/&.,'!?]*$"#
    )

    public static func parse(_ source: String) -> [ScriptCue] {
        let text = source as NSString
        var cues: [ScriptCue] = []
        var lineStart = 0

        while lineStart < text.length {
            var lineEnd = 0
            var contentsEnd = 0
            text.getLineStart(nil, end: &lineEnd, contentsEnd: &contentsEnd,
                              for: NSRange(location: lineStart, length: 0))

            let contentRange = NSRange(location: lineStart, length: contentsEnd - lineStart)
            let line = text.substring(with: contentRange)

            if let headerRange = headerRange(in: line, lineStart: lineStart) {
                cues.append(ScriptCue(
                    kind: .header,
                    range: headerRange,
                    text: text.substring(with: headerRange)
                ))
            } else {
                let commentRange = commentRange(in: line, lineStart: lineStart)
                if let commentRange {
                    cues.append(ScriptCue(
                        kind: .comment,
                        range: commentRange,
                        text: text.substring(with: commentRange)
                    ))
                }

                for bracketRange in bracketRanges(in: line, lineStart: lineStart) {
                    if let commentRange, NSIntersectionRange(bracketRange, commentRange).length > 0 {
                        continue
                    }
                    cues.append(ScriptCue(
                        kind: .stageDirection,
                        range: bracketRange,
                        text: text.substring(with: bracketRange)
                    ))
                }
            }

            if lineEnd <= lineStart { break }
            lineStart = lineEnd
        }

        return cues.sorted { lhs, rhs in
            if lhs.range.location == rhs.range.location {
                return lhs.range.length > rhs.range.length
            }
            return lhs.range.location < rhs.range.location
        }
    }

    // MARK: - Line scanners

    private static func headerRange(in line: String, lineStart: Int) -> NSRange? {
        let characters = Array(line)
        var index = 0
        while index < characters.count, characters[index] == " " || characters[index] == "\t" {
            index += 1
        }
        guard index < characters.count, characters[index] == "#" else { return nil }

        var hashCount = 0
        while index + hashCount < characters.count, characters[index + hashCount] == "#" {
            hashCount += 1
        }
        guard hashCount <= 6 else { return nil }

        let afterHashes = index + hashCount
        if afterHashes < characters.count {
            let next = characters[afterHashes]
            guard next == " " || next == "\t" else { return nil }
        }

        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return NSRange(location: lineStart + index, length: (line as NSString).length - index)
    }

    private static func commentRange(in line: String, lineStart: Int) -> NSRange? {
        let nsLine = line as NSString
        var searchLocation = 0

        while searchLocation < nsLine.length {
            let searchRange = NSRange(
                location: searchLocation,
                length: nsLine.length - searchLocation
            )
            let tokenRange = nsLine.range(of: "//", options: [], range: searchRange)
            guard tokenRange.location != NSNotFound else { return nil }

            // Do not treat URL schemes ("https://…") as comments. Keep
            // scanning so a real comment later on the same line is still
            // recognized after a URL.
            let isURLScheme = tokenRange.location > 0
                && nsLine.substring(
                    with: NSRange(location: tokenRange.location - 1, length: 1)
                ) == ":"

            if !isURLScheme {
                return NSRange(
                    location: lineStart + tokenRange.location,
                    length: nsLine.length - tokenRange.location
                )
            }

            searchLocation = NSMaxRange(tokenRange)
        }

        return nil
    }

    private static func bracketRanges(in line: String, lineStart: Int) -> [NSRange] {
        guard let bracketRegex else { return [] }
        let nsLine = line as NSString
        let fullRange = NSRange(location: 0, length: nsLine.length)
        let matches = bracketRegex.matches(in: line, options: [], range: fullRange)

        return matches.compactMap { match in
            guard match.numberOfRanges > 1 else { return nil }
            let contentRange = match.range(at: 1)
            guard contentRange.location != NSNotFound,
                  let swiftRange = Range(contentRange, in: line)
            else { return nil }

            let content = String(line[swiftRange]).trimmingCharacters(in: .whitespaces)
            guard !content.isEmpty else { return nil }
            guard isCueContent(content) else { return nil }

            return NSRange(
                location: lineStart + match.range.location,
                length: match.range.length
            )
        }
    }

    private static func isCueContent(_ content: String) -> Bool {
        let nsContent = content as NSString
        let range = NSRange(location: 0, length: nsContent.length)

        if let uppercaseCueRegex,
           uppercaseCueRegex.firstMatch(in: content, options: [], range: range) != nil {
            return true
        }
        return knownCueWords.contains(content.lowercased())
    }
}

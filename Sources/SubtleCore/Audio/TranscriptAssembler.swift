import Foundation

/// Joins recognition-session transcripts into one continuous transcript.
///
/// Apple's recognizer reports cumulative text per task. When a task is rolled
/// over, the next task often re-recognizes the last few words. `merge` removes
/// that boundary overlap so the alignment engine sees each word once.
public struct TranscriptAssembler: Equatable, Sendable {

    public private(set) var committedSegments: [String]
    public private(set) var currentSegment: String

    public init(committedSegments: [String] = [], currentSegment: String = "") {
        self.committedSegments = committedSegments
        self.currentSegment = currentSegment
    }

    public var committedText: String {
        var result = ""
        for segment in committedSegments {
            result = Self.merge(result, segment)
        }
        return result
    }

    public var fullTranscript: String {
        Self.merge(committedText, currentSegment)
    }

    public var isEmpty: Bool {
        committedSegments.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            && currentSegment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public mutating func updateCurrent(_ text: String) {
        currentSegment = text
    }

    public mutating func commitCurrent() {
        let trimmed = currentSegment.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            committedSegments.append(trimmed)
        }
        currentSegment = ""
    }

    public mutating func appendFinal(_ text: String) {
        updateCurrent(text)
        commitCurrent()
    }

    public mutating func reset() {
        committedSegments = []
        currentSegment = ""
    }

    /// Joins two transcript fragments, removing the longest word overlap.
    public static func merge(_ existing: String, _ newText: String) -> String {
        let existingTrimmed = existing.trimmingCharacters(in: .whitespacesAndNewlines)
        let newTrimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)

        if existingTrimmed.isEmpty { return newTrimmed }
        if newTrimmed.isEmpty { return existingTrimmed }

        let existingWords = existingTrimmed
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        let newWords = newTrimmed
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)

        let maximumOverlap = min(existingWords.count, newWords.count)
        var overlap = 0

        if maximumOverlap > 0 {
            for length in stride(from: maximumOverlap, through: 1, by: -1) {
                let existingSuffix = existingWords.suffix(length).map(comparisonKey)
                let newPrefix = newWords.prefix(length).map(comparisonKey)
                if existingSuffix == newPrefix {
                    overlap = length
                    break
                }
            }
        }

        let appended = newWords.dropFirst(overlap)
        guard !appended.isEmpty else { return existingTrimmed }
        return existingTrimmed + " " + appended.joined(separator: " ")
    }

    private static func comparisonKey(_ word: String) -> String {
        TextNormalizer.normalizeWord(word)
    }
}

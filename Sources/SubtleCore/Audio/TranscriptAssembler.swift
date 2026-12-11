import Foundation

/// Joins recognition-session transcripts into one continuous transcript.
///
/// Apple's recognizer reports cumulative text per task. When a task is rolled
/// over, the next task often re-recognizes the last few words. `merge` removes
/// that boundary overlap so the alignment engine sees each word once.
///
/// During a rollover the retiring task keeps receiving audio for a short
/// overlap window and may emit final words after the new task has already
/// started. Those trailing words live in `pendingTail` until the handoff
/// finishes, so `fullTranscript` includes them without letting them clobber
/// the new session's current segment. `commitPendingTail()` folds them into
/// the committed segments when the old task is retired.
public struct TranscriptAssembler: Equatable, Sendable {

    public private(set) var committedSegments: [String]
    public private(set) var currentSegment: String
    /// Trailing text from a retiring recognition session during rollover.
    public private(set) var pendingTail: String

    public init(
        committedSegments: [String] = [],
        currentSegment: String = "",
        pendingTail: String = ""
    ) {
        self.committedSegments = committedSegments
        self.currentSegment = currentSegment
        self.pendingTail = pendingTail
    }

    public var committedText: String {
        var result = ""
        for segment in committedSegments {
            result = Self.merge(result, segment)
        }
        return result
    }

    public var fullTranscript: String {
        Self.merge(Self.merge(committedText, pendingTail), currentSegment)
    }

    public var isEmpty: Bool {
        committedSegments.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            && currentSegment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && pendingTail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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

    /// Updates the trailing transcript reported by a retiring session during
    /// the rollover overlap. Later calls replace earlier cumulative text.
    public mutating func updatePendingTail(_ text: String) {
        pendingTail = text
    }

    /// Folds the retiring session's trailing text into the committed segments.
    /// Overlap with the new session's current segment is removed by `merge`.
    public mutating func commitPendingTail() {
        let trimmed = pendingTail.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            committedSegments.append(trimmed)
        }
        pendingTail = ""
    }

    public mutating func clearPendingTail() {
        pendingTail = ""
    }

    public mutating func reset() {
        committedSegments = []
        currentSegment = ""
        pendingTail = ""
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

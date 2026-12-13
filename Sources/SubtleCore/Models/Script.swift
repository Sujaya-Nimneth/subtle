import Foundation

/// A saved teleprompter script.
///
/// Statistics are derived from the same tokenizer used by the alignment engine,
/// so the editor's word count and estimated speaking time match what the
/// teleprompter will actually expect the speaker to say.
public struct Script: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var body: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String = "Untitled",
        body: String = "",
        createdAt: Date = Date(),
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }

    /// A non-empty title suitable for menus and lists.
    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled" : trimmed
    }

    public var isEmpty: Bool {
        body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Word count, character count, and duration helpers measured from the
    /// same tokenizer the teleprompter uses.
    public var statistics: ScriptStatistics {
        ScriptStatistics.measure(body)
    }

    /// Spoken word count, excluding cues, comments, and headers.
    public var wordCount: Int {
        statistics.wordCount
    }

    public var characterCount: Int {
        statistics.characterCount
    }

    public func estimatedDuration(wordsPerMinute: Double) -> TimeInterval {
        statistics.estimatedDuration(wordsPerMinute: wordsPerMinute)
    }

    /// "m:ss" or "h:mm:ss" for display next to the word count.
    public func estimatedDurationString(wordsPerMinute: Double) -> String {
        statistics.estimatedDurationString(wordsPerMinute: wordsPerMinute)
    }
}

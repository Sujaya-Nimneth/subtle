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

    /// Spoken word count, excluding cues, comments, and headers.
    public var wordCount: Int {
        ScriptTokenizer().tokenize(body).wordCount
    }

    public var characterCount: Int {
        body.count
    }

    public func estimatedDuration(wordsPerMinute: Double) -> TimeInterval {
        guard wordsPerMinute > 0 else { return 0 }
        return Double(wordCount) / wordsPerMinute * 60
    }

    /// "m:ss" or "h:mm:ss" for display next to the word count.
    public func estimatedDurationString(wordsPerMinute: Double) -> String {
        let totalSeconds = Int(estimatedDuration(wordsPerMinute: wordsPerMinute).rounded())
        if totalSeconds >= 3600 {
            return String(
                format: "%d:%02d:%02d",
                totalSeconds / 3600,
                (totalSeconds % 3600) / 60,
                totalSeconds % 60
            )
        }
        return String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
    }
}

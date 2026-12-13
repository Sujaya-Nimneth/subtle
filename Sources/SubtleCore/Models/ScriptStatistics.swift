import Foundation

/// Precomputed script metrics.
///
/// Tokenizing is the expensive part of rendering word counts and speaking
/// times. Views measure a script body once and reuse the result until the
/// body changes instead of re-tokenizing on every render.
public struct ScriptStatistics: Equatable, Sendable {

    public let wordCount: Int
    public let characterCount: Int

    public init(wordCount: Int, characterCount: Int) {
        self.wordCount = wordCount
        self.characterCount = characterCount
    }

    public static let empty = ScriptStatistics(wordCount: 0, characterCount: 0)

    /// Tokenizes `body` exactly as the teleprompter does, so counts match the
    /// words the alignment engine will expect the speaker to say.
    public static func measure(_ body: String) -> ScriptStatistics {
        ScriptStatistics(
            wordCount: ScriptTokenizer().tokenize(body).wordCount,
            characterCount: body.count
        )
    }

    public func estimatedDuration(wordsPerMinute: Double) -> TimeInterval {
        guard wordsPerMinute > 0 else { return 0 }
        return Double(wordCount) / wordsPerMinute * 60
    }

    /// "m:ss" or "h:mm:ss" for display next to the word count.
    public func estimatedDurationString(wordsPerMinute: Double) -> String {
        Self.formatDuration(estimatedDuration(wordsPerMinute: wordsPerMinute))
    }

    /// "m:ss" or "h:mm:ss" for a duration in seconds.
    public static func formatDuration(_ seconds: TimeInterval) -> String {
        let totalSeconds = Int(max(0, seconds).rounded())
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

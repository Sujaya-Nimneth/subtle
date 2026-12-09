import Foundation

/// Text normalization shared by the tokenizer and the alignment engine.
///
/// Script text and live transcription must be reduced to the same canonical
/// form before they can be compared: lowercase, diacritic-folded, and stripped
/// of everything that is not a letter or digit.
public enum TextNormalizer {

    /// Words that carry no script position and should never move the cursor.
    /// Speech recognizers emit these frequently; matching them would cause jitter.
    public static let fillerWords: Set<String> = [
        "um", "umm", "uh", "uhh", "uhm", "erm", "er", "ah", "ahh",
        "eh", "hmm", "hmmm", "mhm", "mm", "mmm", "like"
    ]

    /// Function words that are too common to justify a jump on their own.
    /// The alignment engine requires confirmation before leaping over these.
    public static let stopWords: Set<String> = [
        "a", "an", "the", "and", "or", "but", "to", "of", "in", "on", "at",
        "for", "with", "from", "by", "as", "is", "are", "was", "were", "be",
        "been", "being", "it", "its", "this", "that", "these", "those", "i",
        "you", "he", "she", "we", "they", "me", "him", "her", "us", "them",
        "my", "your", "his", "our", "their", "not", "no", "do", "does", "did",
        "have", "has", "had", "can", "could", "will", "would", "should", "may",
        "might", "must", "so", "if", "then", "than", "there", "here", "when",
        "what", "which", "who", "whom", "whose", "how", "why", "all", "any",
        "some", "just", "very", "really", "also", "about", "into", "over",
        "under", "again", "once", "only", "own", "same", "too", "up", "down",
        "out", "off", "now", "ever", "each", "few", "more", "most", "other"
    ]

    /// Case-, width-, and diacritic-insensitive folding.
    public static func folded(_ text: String) -> String {
        text.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US")
        )
        .lowercased(with: Locale(identifier: "en_US"))
    }

    /// Canonical comparison form: letters and digits only.
    ///
    /// Apostrophes are removed so "don't" and "dont" compare equal; hyphens and
    /// punctuation are removed so streaming fragments normalize cleanly.
    public static func normalizeWord(_ raw: String) -> String {
        let foldedText = folded(raw)
        var scalars = String.UnicodeScalarView()
        for scalar in foldedText.unicodeScalars
        where CharacterSet.alphanumerics.contains(scalar) {
            scalars.append(scalar)
        }
        return String(scalars)
    }

    public static func isFiller(_ word: String) -> Bool {
        fillerWords.contains(normalizeWord(word))
    }

    public static func isStopWord(_ word: String) -> Bool {
        stopWords.contains(normalizeWord(word))
    }

    /// Expands a single token into the normalized words used for matching.
    ///
    /// Numbers, currency, percentages, ordinals, times, and abbreviations are
    /// expanded exactly as they are on the script side so both streams meet in
    /// the same canonical vocabulary.
    public static func matchWords(for raw: String) -> [String] {
        if let expanded = NumberExpander.expand(raw), !expanded.isEmpty {
            return expanded
        }
        let normalized = normalizeWord(raw)
        return normalized.isEmpty ? [] : [normalized]
    }
}

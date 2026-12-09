import Foundation

/// Word-level similarity used by the alignment engine.
///
/// Combines normalized Levenshtein distance with a Soundex phonetic comparison
/// so homophones ("their"/"there", "to"/"too"/"two") and small mishearings
/// still match, while partial streaming prefixes are recognized early.
public enum FuzzyMatcher {

    /// Similarity in `0...1`. Inputs are expected to be normalized words.
    public static func similarity(_ lhs: String, _ rhs: String) -> Double {
        if lhs == rhs { return 1 }
        if lhs.isEmpty || rhs.isEmpty { return 0 }

        let maxLength = max(lhs.count, rhs.count)
        let distance = levenshteinDistance(lhs, rhs)
        var score = 1 - (Double(distance) / Double(maxLength))

        let lhsSoundex = soundex(lhs)
        let rhsSoundex = soundex(rhs)
        if !lhsSoundex.isEmpty,
           lhsSoundex == rhsSoundex,
           min(lhs.count, rhs.count) >= 2 {
            score = max(score, 0.9)
        }

        let shorter = lhs.count <= rhs.count ? lhs : rhs
        let longer = lhs.count <= rhs.count ? rhs : lhs
        if shorter.count >= 3,
           !TextNormalizer.isStopWord(shorter),
           longer.hasPrefix(shorter),
           Double(shorter.count) / Double(longer.count) >= 0.5 {
            score = max(score, 0.82)
        }

        return score
    }

    /// Classic dynamic-programming edit distance.
    public static func levenshteinDistance(_ lhs: String, _ rhs: String) -> Int {
        let lhsCharacters = Array(lhs)
        let rhsCharacters = Array(rhs)

        if lhsCharacters.isEmpty { return rhsCharacters.count }
        if rhsCharacters.isEmpty { return lhsCharacters.count }

        var previous = Array(0...rhsCharacters.count)
        var current = [Int](repeating: 0, count: rhsCharacters.count + 1)

        for i in 1...lhsCharacters.count {
            current[0] = i
            for j in 1...rhsCharacters.count {
                let substitutionCost = lhsCharacters[i - 1] == rhsCharacters[j - 1] ? 0 : 1
                current[j] = min(
                    previous[j] + 1,
                    current[j - 1] + 1,
                    previous[j - 1] + substitutionCost
                )
            }
            swap(&previous, &current)
        }

        return previous[rhsCharacters.count]
    }

    /// American Soundex code, used as a cheap phonetic equality test.
    public static func soundex(_ word: String) -> String {
        let letters = Array(word.uppercased())
        guard let first = letters.first, first.isLetter else { return "" }

        let mapping: [Character: Character] = [
            "B": "1", "F": "1", "P": "1", "V": "1",
            "C": "2", "G": "2", "J": "2", "K": "2",
            "Q": "2", "S": "2", "X": "2", "Z": "2",
            "D": "3", "T": "3",
            "L": "4",
            "M": "5", "N": "5",
            "R": "6"
        ]

        var result = String(first)
        var previousCode = mapping[first]

        for character in letters.dropFirst() {
            if character == "H" || character == "W" {
                // H and W are transparent in Soundex: they neither add a code
                // nor break a run of the same code.
                continue
            }
            guard let code = mapping[character] else {
                previousCode = nil // vowels reset the code run
                continue
            }
            if code != previousCode {
                result.append(code)
                previousCode = code
            }
            if result.count == 4 { break }
        }

        while result.count < 4 {
            result.append("0")
        }
        return result
    }
}

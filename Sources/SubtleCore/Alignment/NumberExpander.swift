import Foundation

/// Converts written numbers, currency, percentages, ordinals, times, and common
/// abbreviations into the words a speaker actually says.
///
/// The same expansion runs over the script and over live transcription, so a
/// script that reads "$50" and a transcript that reads "fifty dollars" produce
/// identical match tokens.
public enum NumberExpander {

    // MARK: - Public API

    /// Returns normalized spoken words for a token, or `nil` when the token is
    /// ordinary prose that needs no expansion.
    public static func expand(_ raw: String) -> [String]? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let words = expandCurrency(trimmed) { return words }
        if let words = expandPercent(trimmed) { return words }
        if let words = expandTime(trimmed) { return words }
        if let words = expandOrdinal(trimmed) { return words }
        if let words = expandPlainNumber(trimmed) { return words }
        if let words = expandAbbreviation(trimmed) { return words }
        return nil
    }

    // MARK: - Currency

    private static func expandCurrency(_ raw: String) -> [String]? {
        guard let regex = currencyRegex,
              let match = firstMatch(regex, in: raw),
              let symbol = group(match, 1, in: raw),
              let amount = group(match, 2, in: raw)
        else { return nil }
        return currencyWords(symbol: symbol, amount: amount)
    }

    private static func currencyWords(symbol: String, amount: String) -> [String]? {
        let parts = amount.split(separator: ".", omittingEmptySubsequences: false)
        let wholeString = String(parts.first ?? "0")
        var fractionString = parts.count > 1 ? String(parts[1]) : ""

        // Pad or trim to two minor-unit digits: "$50.5" means fifty cents,
        // "$50.567" is rounded down to fifty-six cents.
        if fractionString.count == 1 { fractionString += "0" }
        if fractionString.count > 2 { fractionString = String(fractionString.prefix(2)) }

        let wholeValue = Decimal(string: wholeString.replacingOccurrences(of: ",", with: ""),
                                 locale: Locale(identifier: "en_US_POSIX")) ?? 0
        let fractionValue = Int(fractionString) ?? 0

        var words: [String] = []

        if wholeValue != 0 {
            guard let wholeWords = numberWords(wholeString) else { return nil }
            words += wholeWords
            words.append(currencyUnit(symbol: symbol, plural: wholeValue != 1))
        }

        if fractionValue > 0 {
            if !words.isEmpty { words.append("and") }
            guard let fractionWords = numberWords(String(fractionValue)) else { return nil }
            words += fractionWords
            words.append(minorUnit(symbol: symbol, plural: fractionValue != 1))
        }

        if words.isEmpty {
            words = ["zero", currencyUnit(symbol: symbol, plural: true)]
        }
        return words
    }

    private static func currencyUnit(symbol: String, plural: Bool) -> String {
        switch symbol {
        case "$": return plural ? "dollars" : "dollar"
        case "€": return plural ? "euros" : "euro"
        case "£": return plural ? "pounds" : "pound"
        case "¥": return "yen"
        default: return plural ? "units" : "unit"
        }
    }

    private static func minorUnit(symbol: String, plural: Bool) -> String {
        switch symbol {
        case "£": return plural ? "pence" : "penny"
        case "¥": return "sen"
        default: return plural ? "cents" : "cent"
        }
    }

    // MARK: - Percent

    private static func expandPercent(_ raw: String) -> [String]? {
        guard let regex = percentRegex,
              let match = firstMatch(regex, in: raw),
              let number = group(match, 1, in: raw),
              let words = numberWords(number)
        else { return nil }
        return words + ["percent"]
    }

    // MARK: - Time

    private static func expandTime(_ raw: String) -> [String]? {
        if let regex = clockRegex,
           let match = firstMatch(regex, in: raw),
           let hour = group(match, 1, in: raw) {
            let minute = group(match, 2, in: raw)
            let second = group(match, 3, in: raw)
            return timeWords(hour: hour, minute: minute, second: second, meridiem: nil)
        }

        if let regex = meridiemRegex,
           let match = firstMatch(regex, in: raw),
           let hour = group(match, 1, in: raw) {
            let minute = group(match, 2, in: raw)
            let meridiem = group(match, 3, in: raw)
            return timeWords(hour: hour, minute: minute, second: nil, meridiem: meridiem)
        }
        return nil
    }

    private static func timeWords(
        hour: String,
        minute: String?,
        second: String?,
        meridiem: String?
    ) -> [String]? {
        guard var hourValue = Int(hour) else { return nil }
        let minuteValue = Int(minute ?? "0") ?? 0
        var words: [String] = []

        if let meridiem {
            let isPM = meridiem.lowercased().hasPrefix("p")
            if hourValue == 0 { hourValue = 12 }
            if hourValue > 12 { hourValue -= 12 }
            guard let hourWords = numberWords(String(hourValue)) else { return nil }
            words += hourWords
            if minuteValue == 0 {
                // "9 PM" and "9:00 PM" are both spoken as "nine PM"; keep the
                // canonical form identical for both spellings.
                words.append(isPM ? "pm" : "am")
            } else {
                if minuteValue < 10 { words.append("oh") }
                guard let minuteWords = numberWords(String(minuteValue)) else { return nil }
                words += minuteWords
                words.append(isPM ? "pm" : "am")
            }
        } else {
            guard let hourWords = numberWords(String(hourValue)) else { return nil }
            words += hourWords
            if minuteValue == 0 {
                words.append("oclock")
            } else {
                if minuteValue < 10 { words.append("oh") }
                guard let minuteWords = numberWords(String(minuteValue)) else { return nil }
                words += minuteWords
            }
        }

        if let second, let secondValue = Int(second), secondValue > 0 {
            guard let secondWords = numberWords(String(secondValue)) else { return nil }
            words += ["and"] + secondWords + ["seconds"]
        }
        return words
    }

    // MARK: - Ordinals

    private static func expandOrdinal(_ raw: String) -> [String]? {
        guard let regex = ordinalRegex,
              let match = firstMatch(regex, in: raw),
              let number = group(match, 1, in: raw),
              var words = numberWords(number),
              let last = words.last,
              let ordinal = ordinalMap[last]
        else { return nil }
        words[words.count - 1] = ordinal
        return words
    }

    private static let ordinalMap: [String: String] = [
        "one": "first", "two": "second", "three": "third", "four": "fourth",
        "five": "fifth", "six": "sixth", "seven": "seventh", "eight": "eighth",
        "nine": "ninth", "ten": "tenth", "eleven": "eleventh", "twelve": "twelfth",
        "thirteen": "thirteenth", "fourteen": "fourteenth", "fifteen": "fifteenth",
        "sixteen": "sixteenth", "seventeen": "seventeenth", "eighteen": "eighteenth",
        "nineteen": "nineteenth", "twenty": "twentieth", "thirty": "thirtieth",
        "forty": "fortieth", "fifty": "fiftieth", "sixty": "sixtieth",
        "seventy": "seventieth", "eighty": "eightieth", "ninety": "ninetieth",
        "hundred": "hundredth", "thousand": "thousandth", "million": "millionth",
        "billion": "billionth", "trillion": "trillionth"
    ]

    // MARK: - Plain numbers

    private static func expandPlainNumber(_ raw: String) -> [String]? {
        guard let regex = plainNumberRegex,
              let match = firstMatch(regex, in: raw),
              let integer = group(match, 1, in: raw)
        else { return nil }
        let fraction = group(match, 2, in: raw) ?? ""
        return numberWords(integer + fraction)
    }

    // MARK: - Abbreviations

    private static let abbreviations: [String: [String]] = [
        "mr": ["mister"],
        "mrs": ["missus"],
        "ms": ["miss"],
        "dr": ["doctor"],
        "prof": ["professor"],
        "sr": ["senior"],
        "jr": ["junior"],
        "vs": ["versus"],
        "etc": ["et", "cetera"],
        "eg": ["for", "example"],
        "ie": ["that", "is"],
        "approx": ["approximately"],
        "dept": ["department"],
        "govt": ["government"],
        "mt": ["mount"],
        "hr": ["hour"],
        "hrs": ["hours"],
        "min": ["minute"],
        "mins": ["minutes"],
        "sec": ["second"],
        "secs": ["seconds"],
        "vol": ["volume"],
        "fig": ["figure"],
        "figs": ["figures"],
        "misc": ["miscellaneous"],
        "&": ["and"]
    ]

    /// Abbreviations that are unambiguous even without a trailing period.
    private static let alwaysExpandAbbreviations: Set<String> = [
        "etc", "eg", "ie", "vs", "approx", "misc", "&"
    ]

    private static func expandAbbreviation(_ raw: String) -> [String]? {
        if raw == "&" { return ["and"] }

        let key = TextNormalizer.folded(raw)
            .replacingOccurrences(of: ".", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " \t\n\"'“”‘’()[]{},;:!?-–—"))

        guard let words = abbreviations[key] else { return nil }

        let hasPeriod = raw.contains(".")
        let isCapitalized = raw.first.map { $0.isUppercase } ?? false
        if hasPeriod || isCapitalized || alwaysExpandAbbreviations.contains(key) {
            return words
        }
        return nil
    }

    // MARK: - Number formatting

    /// `NumberFormatter` is expensive to create and not thread-safe, so one
    /// shared spell-out formatter is reused behind a lock. Script tokenization
    /// can run on a background task while live transcripts expand numbers on
    /// the main actor.
    private static let spellOutLock = NSLock()
    private static let spellOutFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .spellOut
        formatter.locale = Locale(identifier: "en_US")
        return formatter
    }()

    private static func numberWords(_ raw: String) -> [String]? {
        let cleaned = raw.replacingOccurrences(of: ",", with: "")
        guard !cleaned.isEmpty,
              let decimal = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
        else { return nil }

        spellOutLock.lock()
        let spelled = spellOutFormatter.string(from: NSDecimalNumber(decimal: decimal))
        spellOutLock.unlock()

        guard let spelled else { return nil }
        return splitSpelled(spelled)
    }

    private static func splitSpelled(_ text: String) -> [String] {
        text.lowercased(with: Locale(identifier: "en_US"))
            .split { character in
                character == " " || character == "-" || character == "\u{2011}"
            }
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    // MARK: - Regex helpers

    private static func regex(_ pattern: String, options: NSRegularExpression.Options = []) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: options)
    }

    private static let currencyRegex = regex(
        #"^\s*["'“”‘’(\[]*\s*([$€£¥])\s*([+-]?[0-9][0-9,]*(?:\.[0-9]{1,2})?)\s*["'“”‘’)\].,;:!?]*\s*$"#
    )

    private static let percentRegex = regex(
        #"^\s*["'“”‘’(\[]*\s*([+-]?[0-9][0-9,]*(?:\.[0-9]+)?)\s*%\s*["'“”‘’)\].,;:!?]*\s*$"#
    )

    private static let clockRegex = regex(
        #"^\s*["'“”‘’(\[]*\s*([0-9]{1,2}):([0-9]{2})(?::([0-9]{2}))?\s*["'“”‘’)\].,;:!?]*\s*$"#
    )

    private static let meridiemRegex = regex(
        #"^\s*["'“”‘’(\[]*\s*([0-9]{1,2})(?::([0-9]{2}))?\s*(a\.?m\.?|p\.?m\.?)\s*["'“”‘’)\].,;:!?]*\s*$"#,
        options: [.caseInsensitive]
    )

    private static let ordinalRegex = regex(
        #"^\s*["'“”‘’(\[]*\s*([0-9][0-9,]*)\s*(?:st|nd|rd|th)\s*["'“”‘’)\].,;:!?]*\s*$"#,
        options: [.caseInsensitive]
    )

    private static let plainNumberRegex = regex(
        #"^\s*["'“”‘’(\[]*\s*([+-]?[0-9]{1,3}(?:,[0-9]{3})+|[+-]?[0-9]+)(\.[0-9]+)?\s*["'“”‘’)\].,;:!?]*\s*$"#
    )

    private static func firstMatch(_ regex: NSRegularExpression, in text: String) -> NSTextCheckingResult? {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range)
    }

    private static func group(_ match: NSTextCheckingResult, _ index: Int, in text: String) -> String? {
        guard index < match.numberOfRanges else { return nil }
        let range = match.range(at: index)
        guard range.location != NSNotFound, let swiftRange = Range(range, in: text) else { return nil }
        return String(text[swiftRange])
    }
}

import Foundation

/// How the teleprompter advances.
public enum PresentationMode: String, Codable, CaseIterable, Sendable, Equatable {
    /// On-device speech recognition drives the cursor.
    case voiceSync
    /// Voice-activity detection gates a constant-WPM scroll.
    case vadPace
    /// Constant speed, no microphone required.
    case fixedWPM
    /// Manual scrolling and nudges only.
    case manual

    public var displayName: String {
        switch self {
        case .voiceSync: return "Voice Sync"
        case .vadPace: return "VAD Pace"
        case .fixedWPM: return "Fixed WPM"
        case .manual: return "Manual"
        }
    }

    public var explanation: String {
        switch self {
        case .voiceSync:
            return "Follow your spoken words with on-device recognition."
        case .vadPace:
            return "Advance at your WPM only while the microphone hears speech."
        case .fixedWPM:
            return "Scroll at a constant speed without using the microphone."
        case .manual:
            return "Hold position; advance only with hotkeys or the controls."
        }
    }
}

/// All user preferences, persisted as JSON in `UserDefaults`.
///
/// Decoding is intentionally forgiving: every key is optional and missing or
/// malformed values fall back to defaults. New settings can be added without
/// invalidating an existing install's preferences.
public struct AppSettings: Codable, Equatable, Sendable {

    // MARK: Appearance

    public var fontSize: Double = 28
    public var lineHeightMultiple: Double = 1.25
    /// Fraction of the overlay width used for the text column (narrower = less eye travel).
    public var columnWidth: Double = 0.86
    public var textColorHex: String = "#FFFFFF"
    public var backgroundOpacity: Double = 1.0
    public var mirrorMode: Bool = false
    public var showFocalLine: Bool = false

    // MARK: Behavior

    public var mode: PresentationMode = .voiceSync
    public var wordsPerMinute: Double = 140
    /// 0…1; higher values damp the scroll more aggressively.
    public var scrollSmoothness: Double = 0.82
    /// Similarity threshold for a word match (0.5 loose … 0.95 strict).
    public var alignmentStrictness: Double = 0.72
    public var stealthMode: Bool = true
    public var clickThrough: Bool = false
    public var targetDisplayID: UInt32?

    // MARK: Overlay geometry

    public var overlayWidth: Double = 520
    public var overlayHeight: Double = 300
    /// Where the active word sits vertically in the overlay (0…1 from the top).
    public var focalLineFraction: Double = 0.38

    // MARK: Audio

    public var inputDeviceUID: String?
    public var speechLocaleIdentifier: String = "en-US"
    /// Seconds between recognition-session rollovers. Kept below Apple's
    /// ~60-second degradation point, ideally in the 45–50 range.
    public var sessionRolloverSeconds: Double = 46
    /// 0…1 microphone RMS threshold multiplier for VAD.
    public var vadSensitivity: Double = 0.5

    // MARK: Hotkeys and onboarding

    /// Keyed by `HotkeyAction.rawValue`.
    public var hotkeys: [String: Hotkey] = HotkeyAction.defaultBindings
    public var hasCompletedOnboarding: Bool = false

    public init() {}

    public static let `default` = AppSettings()

    // MARK: - Convenience

    public func hotkey(for action: HotkeyAction) -> Hotkey {
        hotkeys[action.rawValue] ?? action.defaultHotkey
    }

    public mutating func setHotkey(_ hotkey: Hotkey, for action: HotkeyAction) {
        hotkeys[action.rawValue] = hotkey
    }

    /// Clamps values into safe ranges and fills in missing hotkey bindings.
    public func normalized() -> AppSettings {
        var copy = self

        copy.fontSize = min(max(copy.fontSize, 12), 96)
        copy.lineHeightMultiple = min(max(copy.lineHeightMultiple, 1.0), 2.0)
        copy.columnWidth = min(max(copy.columnWidth, 0.4), 1.0)
        copy.backgroundOpacity = min(max(copy.backgroundOpacity, 0.2), 1.0)
        copy.textColorHex = Self.normalizedHex(copy.textColorHex)
        copy.wordsPerMinute = min(max(copy.wordsPerMinute, 60), 260)
        copy.scrollSmoothness = min(max(copy.scrollSmoothness, 0.1), 1.0)
        copy.alignmentStrictness = min(max(copy.alignmentStrictness, 0.5), 0.95)
        copy.sessionRolloverSeconds = min(max(copy.sessionRolloverSeconds, 20), 55)
        copy.vadSensitivity = min(max(copy.vadSensitivity, 0.0), 1.0)
        copy.overlayWidth = min(max(copy.overlayWidth, 320), 1200)
        copy.overlayHeight = min(max(copy.overlayHeight, 160), 800)
        copy.focalLineFraction = min(max(copy.focalLineFraction, 0.15), 0.75)
        if copy.speechLocaleIdentifier.trimmingCharacters(in: .whitespaces).isEmpty {
            copy.speechLocaleIdentifier = "en-US"
        }

        var mergedHotkeys = HotkeyAction.defaultBindings
        for (key, value) in copy.hotkeys {
            mergedHotkeys[key] = value
        }
        copy.hotkeys = mergedHotkeys

        return copy
    }

    private static func normalizedHex(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let candidate = trimmed.hasPrefix("#") ? trimmed : "#" + trimmed
        let digits = candidate.dropFirst()
        let valid = digits.count == 6 && digits.allSatisfy { $0.isHexDigit }
        return valid ? candidate : "#FFFFFF"
    }

    // MARK: - Codable

    private enum CodingKeys: String, CodingKey {
        case fontSize, lineHeightMultiple, columnWidth, textColorHex, backgroundOpacity
        case mirrorMode, showFocalLine
        case mode, wordsPerMinute, scrollSmoothness, alignmentStrictness
        case stealthMode, clickThrough, targetDisplayID
        case overlayWidth, overlayHeight, focalLineFraction
        case inputDeviceUID, speechLocaleIdentifier, sessionRolloverSeconds, vadSensitivity
        case hotkeys, hasCompletedOnboarding
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = AppSettings.default

        fontSize = try container.decodeIfPresent(Double.self, forKey: .fontSize) ?? fallback.fontSize
        lineHeightMultiple = try container.decodeIfPresent(Double.self, forKey: .lineHeightMultiple) ?? fallback.lineHeightMultiple
        columnWidth = try container.decodeIfPresent(Double.self, forKey: .columnWidth) ?? fallback.columnWidth
        textColorHex = try container.decodeIfPresent(String.self, forKey: .textColorHex) ?? fallback.textColorHex
        backgroundOpacity = try container.decodeIfPresent(Double.self, forKey: .backgroundOpacity) ?? fallback.backgroundOpacity
        mirrorMode = try container.decodeIfPresent(Bool.self, forKey: .mirrorMode) ?? fallback.mirrorMode
        showFocalLine = try container.decodeIfPresent(Bool.self, forKey: .showFocalLine) ?? fallback.showFocalLine

        if let rawMode = try? container.decodeIfPresent(String.self, forKey: .mode),
           let parsedMode = PresentationMode(rawValue: rawMode) {
            mode = parsedMode
        } else {
            mode = fallback.mode
        }

        wordsPerMinute = try container.decodeIfPresent(Double.self, forKey: .wordsPerMinute) ?? fallback.wordsPerMinute
        scrollSmoothness = try container.decodeIfPresent(Double.self, forKey: .scrollSmoothness) ?? fallback.scrollSmoothness
        alignmentStrictness = try container.decodeIfPresent(Double.self, forKey: .alignmentStrictness) ?? fallback.alignmentStrictness
        stealthMode = try container.decodeIfPresent(Bool.self, forKey: .stealthMode) ?? fallback.stealthMode
        clickThrough = try container.decodeIfPresent(Bool.self, forKey: .clickThrough) ?? fallback.clickThrough

        if let displayID = try? container.decodeIfPresent(UInt32.self, forKey: .targetDisplayID) {
            targetDisplayID = displayID
        } else {
            targetDisplayID = nil
        }

        overlayWidth = try container.decodeIfPresent(Double.self, forKey: .overlayWidth) ?? fallback.overlayWidth
        overlayHeight = try container.decodeIfPresent(Double.self, forKey: .overlayHeight) ?? fallback.overlayHeight
        focalLineFraction = try container.decodeIfPresent(Double.self, forKey: .focalLineFraction) ?? fallback.focalLineFraction

        inputDeviceUID = try? container.decodeIfPresent(String.self, forKey: .inputDeviceUID)
        speechLocaleIdentifier = try container.decodeIfPresent(String.self, forKey: .speechLocaleIdentifier) ?? fallback.speechLocaleIdentifier
        sessionRolloverSeconds = try container.decodeIfPresent(Double.self, forKey: .sessionRolloverSeconds) ?? fallback.sessionRolloverSeconds
        vadSensitivity = try container.decodeIfPresent(Double.self, forKey: .vadSensitivity) ?? fallback.vadSensitivity

        if let decodedHotkeys = try? container.decodeIfPresent([String: Hotkey].self, forKey: .hotkeys) {
            hotkeys = decodedHotkeys
        } else {
            hotkeys = fallback.hotkeys
        }

        hasCompletedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? fallback.hasCompletedOnboarding

        self = normalized()
    }
}

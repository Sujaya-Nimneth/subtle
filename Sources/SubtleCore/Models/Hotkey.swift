import Foundation

/// Framework-independent modifier set. The application converts these bits to
/// Carbon's `cmdKey` / `optionKey` / `controlKey` / `shiftKey` constants when
/// registering global hotkeys.
public struct HotkeyModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let control = HotkeyModifiers(rawValue: 1 << 0)
    public static let option = HotkeyModifiers(rawValue: 1 << 1)
    public static let shift = HotkeyModifiers(rawValue: 1 << 2)
    public static let command = HotkeyModifiers(rawValue: 1 << 3)
    public static let none: HotkeyModifiers = []

    /// Apple's conventional modifier order: ⌃⌥⇧⌘.
    public var displayString: String {
        var result = ""
        if contains(.control) { result += "⌃" }
        if contains(.option) { result += "⌥" }
        if contains(.shift) { result += "⇧" }
        if contains(.command) { result += "⌘" }
        return result
    }
}

extension HotkeyModifiers: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(UInt32.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// A single global keyboard shortcut.
public struct Hotkey: Codable, Equatable, Hashable, Sendable {
    /// Carbon virtual key code (`kVK_ANSI_T` = 17, `kVK_Space` = 49, …).
    public var keyCode: UInt32
    public var modifiers: HotkeyModifiers
    /// Human-readable key label: "T", "Space", "↑".
    public var displayKey: String

    public init(keyCode: UInt32, modifiers: HotkeyModifiers, displayKey: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.displayKey = displayKey
    }

    public var displayString: String {
        modifiers.displayString + displayKey
    }

    private enum CodingKeys: String, CodingKey {
        case keyCode
        case modifiers
        case displayKey
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        keyCode = try container.decodeIfPresent(UInt32.self, forKey: .keyCode) ?? 0
        modifiers = try container.decodeIfPresent(HotkeyModifiers.self, forKey: .modifiers) ?? [.option, .shift]
        displayKey = try container.decodeIfPresent(String.self, forKey: .displayKey) ?? "?"
    }
}

/// Every global action Subtle can bind.
public enum HotkeyAction: String, CaseIterable, Codable, Sendable, Equatable {
    case toggleOverlay
    case startPause
    case reset
    case nudgeUp
    case nudgeDown
    case switchMode

    public var displayName: String {
        switch self {
        case .toggleOverlay: return "Show / Hide Overlay"
        case .startPause: return "Start / Pause Listening"
        case .reset: return "Reset to Top"
        case .nudgeUp: return "Nudge Up"
        case .nudgeDown: return "Nudge Down"
        case .switchMode: return "Switch Voice / Manual Mode"
        }
    }

    /// Defaults from the product specification (⌥⇧ + key).
    public var defaultHotkey: Hotkey {
        let modifiers: HotkeyModifiers = [.option, .shift]
        switch self {
        case .toggleOverlay:
            return Hotkey(keyCode: 17, modifiers: modifiers, displayKey: "T")
        case .startPause:
            return Hotkey(keyCode: 49, modifiers: modifiers, displayKey: "Space")
        case .reset:
            return Hotkey(keyCode: 15, modifiers: modifiers, displayKey: "R")
        case .nudgeUp:
            return Hotkey(keyCode: 126, modifiers: modifiers, displayKey: "↑")
        case .nudgeDown:
            return Hotkey(keyCode: 125, modifiers: modifiers, displayKey: "↓")
        case .switchMode:
            return Hotkey(keyCode: 46, modifiers: modifiers, displayKey: "M")
        }
    }

    /// Bindings keyed by `rawValue`, ready for `AppSettings.hotkeys`.
    public static var defaultBindings: [String: Hotkey] {
        Dictionary(uniqueKeysWithValues: allCases.map { ($0.rawValue, $0.defaultHotkey) })
    }
}

import AppKit
import Carbon.HIToolbox
import SwiftUI
import SubtleCore

/// Local state for a shortcut recorder row.
@MainActor
final class HotkeyRecorderModel: ObservableObject {

    @Published var isRecording = false
    @Published var capturedHotkey: Hotkey?

    /// Global hotkeys are suspended for the duration of a recording so their
    /// Carbon handler cannot intercept the chord being captured.
    var hotkeys: GlobalHotkeyManager? {
        get { hotkeyManager }
        set { hotkeyManager = newValue }
    }

    /// Nonisolated mirrors so `deinit` (which is never actor-isolated) can
    /// restore the hotkeys if the view disappears mid-recording.
    private nonisolated(unsafe) weak var hotkeyManager: GlobalHotkeyManager?
    private nonisolated(unsafe) var suspendedHotkeys = false

    private var monitor: Any?

    static func accepts(_ modifiers: HotkeyModifiers) -> Bool {
        !modifiers.intersection([.command, .option, .control]).isEmpty
    }

    func startRecording() {
        guard monitor == nil else { return }
        hotkeyManager?.suspend()
        suspendedHotkeys = true
        isRecording = true

        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return nil }

            if event.keyCode == UInt16(kVK_Escape) {
                self.stopRecording()
                return nil
            }

            let modifiers = Self.modifiers(from: event.modifierFlags)
            guard Self.accepts(modifiers) else {
                // Require a non-shift modifier; keep listening.
                return nil
            }

            self.capturedHotkey = Hotkey(
                keyCode: UInt32(event.keyCode),
                modifiers: modifiers,
                displayKey: Self.displayName(for: event)
            )
            self.stopRecording()
            return nil
        }
    }

    func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil

        isRecording = false
        if suspendedHotkeys {
            suspendedHotkeys = false
            hotkeyManager?.resume()
        }
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        if suspendedHotkeys {
            hotkeyManager?.resume()
        }
    }

    private static func modifiers(from flags: NSEvent.ModifierFlags) -> HotkeyModifiers {
        var modifiers: HotkeyModifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        return modifiers
    }

    private static func displayName(for event: NSEvent) -> String {
        switch Int(event.keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "Return"
        case kVK_Tab: return "Tab"
        case kVK_Delete: return "Delete"
        case kVK_ForwardDelete: return "⌦"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_Home: return "Home"
        case kVK_End: return "End"
        case kVK_PageUp: return "PgUp"
        case kVK_PageDown: return "PgDn"
        case kVK_F1...kVK_F20:
            return "F\(Int(event.keyCode) - kVK_F1 + 1)"
        default:
            let characters = event.charactersIgnoringModifiers?.uppercased() ?? ""
            return characters.isEmpty ? "Key\(event.keyCode)" : characters
        }
    }
}

/// Click-to-record control for a global shortcut.
struct HotkeyRecorderView: View {

    @Binding var hotkey: Hotkey
    /// Manager whose global Carbon hotkeys are paused while recording.
    var hotkeyManager: GlobalHotkeyManager?
    @StateObject private var model = HotkeyRecorderModel()

    var body: some View {
        HStack(spacing: 8) {
            Text(hotkey.displayString)
                .font(.system(.body, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.secondary.opacity(0.12))
                )
                .frame(minWidth: 84)

            Button(model.isRecording ? "Press keys…" : "Record") {
                if model.isRecording {
                    model.stopRecording()
                } else {
                    model.startRecording()
                }
            }
            .buttonStyle(.bordered)
            .tint(model.isRecording ? Color.orange : Color.accentColor)
        }
        .onAppear {
            model.hotkeys = hotkeyManager
        }
        .onChange(of: model.capturedHotkey) { _, newValue in
            guard let newValue else { return }
            hotkey = newValue
            model.capturedHotkey = nil
        }
        .onDisappear {
            model.stopRecording()
        }
    }
}

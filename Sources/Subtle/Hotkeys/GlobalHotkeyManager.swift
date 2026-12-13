import Carbon.HIToolbox
import Foundation
import SubtleCore

/// Registers system-wide hotkeys with Carbon's `RegisterEventHotKey`.
///
/// Carbon hotkeys work while another app (Keynote, PowerPoint, a browser) has
/// focus and do not require the Accessibility permission.
final class GlobalHotkeyManager {

    var onAction: ((HotkeyAction) -> Void)?
    /// Reports every action that failed to register in one batch.
    var onRegistrationErrors: (([(HotkeyAction, OSStatus)]) -> Void)?

    private var eventHandler: EventHandlerRef?
    private var registrations: [(action: HotkeyAction, ref: EventHotKeyRef)] = []
    private var activeBindings: [String: Hotkey] = [:]
    private var hasRegisteredBindings = false
    /// Reference count so two shortcut recorders cannot resume global hotkeys
    /// while the other is still capturing keys.
    private var suspensionCount = 0

    private static let signature: OSType = 0x53554254 // 'SUBT'

    deinit {
        unregisterAll()
        if let eventHandler {
            RemoveEventHandler(eventHandler)
        }
    }

    func register(bindings: [String: Hotkey]) {
        activeBindings = bindings
        hasRegisteredBindings = true
        installEventHandlerIfNeeded()
        unregisterAll()

        // While the shortcut recorder is capturing keys, remember the new
        // bindings but leave them unregistered so they cannot swallow the
        // keystroke being recorded.
        guard suspensionCount == 0 else { return }
        registerActiveBindings()
    }

    /// Temporarily unregisters every global hotkey so the Carbon event handler
    /// cannot intercept keys while a shortcut is being recorded.
    func suspend() {
        suspensionCount += 1
        if suspensionCount == 1 {
            unregisterAll()
        }
    }

    /// Re-registers the most recent bindings after recording finishes or is
    /// cancelled. Registration resumes only when the last recorder finishes.
    func resume() {
        guard suspensionCount > 0 else { return }
        suspensionCount -= 1
        guard suspensionCount == 0, hasRegisteredBindings else { return }
        installEventHandlerIfNeeded()
        unregisterAll()
        registerActiveBindings()
    }

    func unregisterAll() {
        for registration in registrations {
            UnregisterEventHotKey(registration.ref)
        }
        registrations.removeAll()
    }

    private func registerActiveBindings() {
        var failures: [(HotkeyAction, OSStatus)] = []

        for (index, action) in HotkeyAction.allCases.enumerated() {
            let hotkey = activeBindings[action.rawValue] ?? action.defaultHotkey
            var reference: EventHotKeyRef?
            let hotkeyID = EventHotKeyID(signature: Self.signature, id: UInt32(index))

            let status = RegisterEventHotKey(
                hotkey.keyCode,
                Self.carbonModifiers(hotkey.modifiers),
                hotkeyID,
                GetApplicationEventTarget(),
                0,
                &reference
            )

            if status == noErr, let reference {
                registrations.append((action, reference))
            } else {
                failures.append((action, status))
            }
        }

        if !failures.isEmpty {
            onRegistrationErrors?(failures)
        }
    }

    // MARK: - Carbon plumbing

    private func installEventHandlerIfNeeded() {
        guard eventHandler == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let event, let userData else {
                    return OSStatus(eventNotHandledErr)
                }

                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else { return status }

                let manager = Unmanaged<GlobalHotkeyManager>
                    .fromOpaque(userData)
                    .takeUnretainedValue()
                let identifier = hotKeyID.id

                DispatchQueue.main.async {
                    manager.handle(identifier: identifier)
                }
                return noErr
            },
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )
    }

    private func handle(identifier: UInt32) {
        let actions = HotkeyAction.allCases
        let index = Int(identifier)
        guard actions.indices.contains(index) else { return }
        onAction?(actions[index])
    }

    private static func carbonModifiers(_ modifiers: HotkeyModifiers) -> UInt32 {
        var result: UInt32 = 0
        if modifiers.contains(.command) { result |= UInt32(cmdKey) }
        if modifiers.contains(.option) { result |= UInt32(optionKey) }
        if modifiers.contains(.control) { result |= UInt32(controlKey) }
        if modifiers.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }
}

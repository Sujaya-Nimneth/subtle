import AppKit
import SubtleCore

/// A display choice for the settings UI.
struct ScreenSnapshot: Identifiable, Equatable {
    let id: UInt32
    let name: String
    let hasNotch: Bool
}

/// Bridges `NSScreen` to the pure geometry calculator in `SubtleCore`.
enum ScreenGeometry {

    static func displayID(for screen: NSScreen) -> UInt32 {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    static func metrics(for screen: NSScreen) -> ScreenMetrics {
        ScreenMetrics(
            frame: screen.frame,
            visibleFrame: screen.visibleFrame,
            safeAreaTop: screen.safeAreaInsets.top,
            auxiliaryTopLeftArea: screen.auxiliaryTopLeftArea,
            auxiliaryTopRightArea: screen.auxiliaryTopRightArea,
            displayID: displayID(for: screen),
            name: screen.localizedName
        )
    }

    /// Chooses the display the overlay should live on.
    ///
    /// Preference order: the user's explicit choice, then a display with a
    /// physical notch (the built-in MacBook screen), then the main screen.
    static func preferredScreen(targetDisplayID: UInt32?) -> NSScreen? {
        let screens = NSScreen.screens
        let id = preferredID(in: screens.map(snapshot), target: targetDisplayID, main: NSScreen.main.map(displayID))
        return screens.first { displayID(for: $0) == id }
    }

    static func preferredID(in screens: [ScreenSnapshot], target: UInt32?, main: UInt32?) -> UInt32? {
        if let target, screens.contains(where: { $0.id == target }) { return target }
        if let notched = screens.first(where: { $0.hasNotch }) { return notched.id }
        if let main, screens.contains(where: { $0.id == main }) { return main }
        return screens.first?.id
    }

    private static func snapshot(_ screen: NSScreen) -> ScreenSnapshot {
        ScreenSnapshot(
            id: displayID(for: screen),
            name: screen.localizedName,
            hasNotch: screen.auxiliaryTopLeftArea != nil && screen.auxiliaryTopRightArea != nil
        )
    }

    static func snapshots() -> [ScreenSnapshot] {
        NSScreen.screens.map(snapshot)
    }
}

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
        guard !screens.isEmpty else { return nil }

        if let targetDisplayID,
           let match = screens.first(where: { displayID(for: $0) == targetDisplayID }) {
            return match
        }

        if let notched = screens.first(where: {
            $0.auxiliaryTopLeftArea != nil && $0.auxiliaryTopRightArea != nil
        }) {
            return notched
        }

        return NSScreen.main ?? screens.first
    }

    static func snapshots() -> [ScreenSnapshot] {
        NSScreen.screens.map { screen in
            ScreenSnapshot(
                id: displayID(for: screen),
                name: screen.localizedName,
                hasNotch: screen.auxiliaryTopLeftArea != nil && screen.auxiliaryTopRightArea != nil
            )
        }
    }
}

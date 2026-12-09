import Foundation

/// Keeps the display awake and App Nap disabled while presenting.
final class PresentationActivity {

    private var token: NSObjectProtocol?

    var isActive: Bool { token != nil }

    func begin() {
        guard token == nil else { return }
        token = ProcessInfo.processInfo.beginActivity(
            options: [.idleDisplaySleepDisabled, .userInitiated],
            reason: "Subtle is presenting a teleprompter"
        )
    }

    func end() {
        guard let token else { return }
        ProcessInfo.processInfo.endActivity(token)
        self.token = nil
    }

    deinit {
        end()
    }
}

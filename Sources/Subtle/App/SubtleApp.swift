import AppKit
import SubtleCore
import SwiftUI

@main
struct SubtleApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("Subtle", systemImage: "text.alignleft") {
            Button("About Subtle") {
                appDelegate.showAboutPanel()
            }

            Divider()

            Button("Quit Subtle") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .menuBarExtraStyle(.menu)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu-bar-only application: no Dock icon, no app switcher entry.
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func showAboutPanel() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: SubtleCore.displayName,
            .applicationVersion: SubtleCore.version,
            .credits: NSAttributedString(
                string: "A 100% offline teleprompter that lives in your MacBook notch."
            )
        ])
        NSApp.activate(ignoringOtherApps: true)
    }
}

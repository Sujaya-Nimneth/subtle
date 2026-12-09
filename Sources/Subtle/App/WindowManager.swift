import AppKit
import SwiftUI

/// Hosts the editor, settings, and onboarding windows.
///
/// Subtle is an accessory app, so these are regular AppKit windows created on
/// demand rather than SwiftUI scene windows.
@MainActor
final class WindowManager {

    private var editorWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?

    func showEditor(appState: AppState) {
        if let editorWindow {
            present(editorWindow)
            return
        }

        let window = makeWindow(
            title: "Subtle — Script Library",
            size: NSSize(width: 980, height: 640),
            rootView: ScriptEditorView(
                appState: appState,
                store: appState.scriptStore
            )
        )
        editorWindow = window
        present(window)
    }

    func showSettings(appState: AppState) {
        if let settingsWindow {
            present(settingsWindow)
            return
        }

        let window = makeWindow(
            title: "Subtle Settings",
            size: NSSize(width: 760, height: 580),
            rootView: SettingsView(
                appState: appState,
                store: appState.settingsStore
            )
        )
        settingsWindow = window
        present(window)
    }

    func showOnboarding(appState: AppState) {
        if let onboardingWindow {
            present(onboardingWindow)
            return
        }

        let window = makeWindow(
            title: "Welcome to Subtle",
            size: NSSize(width: 660, height: 560),
            rootView: OnboardingView(appState: appState)
        )
        window.styleMask.remove(.resizable)
        onboardingWindow = window
        present(window)
    }

    func closeOnboarding() {
        onboardingWindow?.close()
        onboardingWindow = nil
    }

    // MARK: - Helpers

    private func makeWindow<Content: View>(
        title: String,
        size: NSSize,
        rootView: Content
    ) -> NSWindow {
        let hosting = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hosting)
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(size)
        window.minSize = NSSize(width: 560, height: 420)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.center()
        return window
    }

    private func present(_ window: NSWindow) {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

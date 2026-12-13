import AppKit
import SwiftUI

/// Hosts the editor, settings, and onboarding windows.
///
/// Subtle is an accessory app, so these are regular AppKit windows created on
/// demand rather than SwiftUI scene windows.
@MainActor
final class WindowManager {

    /// `NSWindow.delegate` is weak, so the manager retains each observer for
    /// the lifetime of its window.
    private final class WindowCloseObserver: NSObject, NSWindowDelegate {
        private let onClose: @MainActor () -> Void

        init(onClose: @escaping @MainActor () -> Void) {
            self.onClose = onClose
        }

        func windowWillClose(_ notification: Notification) {
            MainActor.assumeIsolated {
                onClose()
            }
        }
    }

    private var editorWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var closeObservers: [WindowCloseObserver] = []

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
            ),
            onClose: { [weak self, weak appState] in
                // Deliver the draft flush synchronously before the hosting
                // view (and its editor model) is released.
                NotificationCenter.default.post(name: .flushScriptEditorDraft, object: nil)
                appState?.scriptStore.saveNow()
                self?.editorWindow = nil
            }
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
            ),
            onClose: { [weak self] in
                self?.settingsWindow = nil
            }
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
            rootView: OnboardingView(appState: appState),
            onClose: { [weak self, weak appState] in
                // Closing the window while "Test Microphone" is active must
                // release the input device, unless a presentation owns it.
                if let appState, !appState.isPresenting {
                    appState.speechEngine.capture.stop()
                }
                self?.onboardingWindow = nil
            }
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
        rootView: Content,
        onClose: (@MainActor () -> Void)? = nil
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

        if let onClose {
            let observer = WindowCloseObserver(onClose: onClose)
            closeObservers.append(observer)
            window.delegate = observer
        }

        return window
    }

    private func present(_ window: NSWindow) {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

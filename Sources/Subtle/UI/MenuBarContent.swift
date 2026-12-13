import AppKit
import SwiftUI
import SubtleCore

struct MenuBarContent: View {

    @ObservedObject var appState: AppState
    @ObservedObject private var store: ScriptStore

    init(appState: AppState) {
        _appState = ObservedObject(wrappedValue: appState)
        _store = ObservedObject(wrappedValue: appState.scriptStore)
    }

    var body: some View {
        Group {
            Button(appState.isOverlayExpanded ? "Hide Teleprompter" : "Show Teleprompter") {
                appState.toggleOverlay()
            }

            Button(appState.isPresenting ? "Pause Listening" : "Start Listening") {
                appState.togglePresentation()
            }

            Button("Paste & Present from Clipboard") {
                appState.pasteAndPresent()
            }
            .disabled(!clipboardHasText)

            Divider()

            Menu("Script: \(appState.currentScriptTitle)") {
                ForEach(store.scripts) { script in
                    Button {
                        appState.selectScript(script.id)
                    } label: {
                        if script.id == store.selectedScriptID {
                            Label(script.displayTitle, systemImage: "checkmark")
                        } else {
                            Text(script.displayTitle)
                        }
                    }
                }

                if store.scripts.isEmpty {
                    Text("No scripts")
                }

                Divider()

                Button("Open Script Library…") {
                    appState.showEditor()
                }
            }

            Menu("Microphone") {
                Toggle("System Default", isOn: Binding(
                    get: { appState.settings.inputDeviceUID == nil },
                    set: { isOn in
                        if isOn { appState.selectInputDevice(uid: nil) }
                    }
                ))

                Divider()

                ForEach(appState.availableInputDevices) { device in
                    Toggle(device.name, isOn: Binding(
                        get: { appState.settings.inputDeviceUID == device.id },
                        set: { isOn in
                            if isOn { appState.selectInputDevice(uid: device.id) }
                        }
                    ))
                }
            }

            Button("Settings…") {
                appState.showSettings()
            }

            Button("Permissions & Diagnostics…") {
                appState.showOnboarding()
            }

            Divider()

            Button("About Subtle") {
                appState.showAbout()
            }

            Button("Quit Subtle") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .onAppear {
            appState.refreshAudioDevices()
        }
    }

    /// Read when the menu opens so the paste action reflects the current
    /// clipboard and visibly disables when there is nothing to present.
    private var clipboardHasText: Bool {
        guard let text = NSPasteboard.general.string(forType: .string) else {
            return false
        }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

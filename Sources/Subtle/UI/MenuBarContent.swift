import AppKit
import SwiftUI

struct MenuBarContent: View {

    @ObservedObject var appState: AppState

    var body: some View {
        Group {
            Button(appState.isOverlayVisible ? "Hide Teleprompter" : "Show Teleprompter") {
                appState.toggleOverlay()
            }

            Button(appState.isPresenting ? "Pause Listening" : "Start Listening") {
                appState.togglePresentation()
            }

            Button("Paste & Present from Clipboard") {
                appState.pasteAndPresent()
            }

            Divider()

            Button("Open Script Library…") {
                appState.showEditor()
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
}

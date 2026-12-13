import AppKit
import Speech
import SwiftUI
import SubtleCore

struct SettingsView: View {

    @ObservedObject var appState: AppState
    @ObservedObject var store: AppSettingsStore

    var body: some View {
        TabView {
            AppearanceSettingsView(store: store)
                .tabItem { Label("Appearance", systemImage: "textformat") }

            BehaviorSettingsView(store: store)
                .tabItem { Label("Behavior", systemImage: "slider.horizontal.3") }

            AudioSettingsView(
                appState: appState,
                store: store,
                permissions: appState.permissions,
                capture: appState.speechEngine.capture
            )
            .tabItem { Label("Audio", systemImage: "mic") }

            HotkeySettingsView(appState: appState, store: store)
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }

            AdvancedSettingsView(
                appState: appState,
                store: store,
                permissions: appState.permissions
            )
            .tabItem { Label("Advanced", systemImage: "gearshape.2") }
        }
        .padding(.top, 6)
        .frame(minWidth: 700, minHeight: 540)
    }
}

// MARK: - Appearance

private struct AppearanceSettingsView: View {

    @ObservedObject var store: AppSettingsStore

    var body: some View {
        Form {
            Section("Typography") {
                settingsSlider("Font size", value: $store.settings.fontSize, range: 14...72) {
                    "\(Int($0)) pt"
                }
                settingsSlider("Line height", value: $store.settings.lineHeightMultiple, range: 1...2) {
                    String(format: "%.2f×", $0)
                }
                settingsSlider("Column width", value: $store.settings.columnWidth, range: 0.4...1) {
                    "\(Int($0 * 100))%"
                }

                ColorPicker(
                    "Text color",
                    selection: Binding(
                        get: { Color(hex: store.settings.textColorHex) },
                        set: { store.settings.textColorHex = $0.hexString() }
                    ),
                    supportsOpacity: false
                )
            }

            Section("Overlay") {
                settingsSlider("Width", value: $store.settings.overlayWidth, range: 360...900) {
                    "\(Int($0)) pt"
                }
                settingsSlider("Height", value: $store.settings.overlayHeight, range: 180...600) {
                    "\(Int($0)) pt"
                }
                settingsSlider("Background opacity", value: $store.settings.backgroundOpacity, range: 0.2...1) {
                    "\(Int($0 * 100))%"
                }

                Toggle("Mirror text for beam-splitter glass", isOn: $store.settings.mirrorMode)
                Toggle("Show reading focal line", isOn: $store.settings.showFocalLine)
                settingsSlider("Focal line position", value: $store.settings.focalLineFraction, range: 0.15...0.75) {
                    "\(Int($0 * 100))%"
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Behavior

/// Tracks connected displays and refreshes when monitors are plugged in or
/// removed. `@StateObject` keeps the observer alive with the view.
@MainActor
private final class DisplayListModel: ObservableObject {

    @Published var screens = ScreenGeometry.snapshots()

    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.screens = ScreenGeometry.snapshots()
            }
        }
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

private struct BehaviorSettingsView: View {

    @ObservedObject var store: AppSettingsStore
    @StateObject private var displays = DisplayListModel()

    var body: some View {
        Form {
            Section("Presentation mode") {
                Picker("Mode", selection: $store.settings.mode) {
                    ForEach(PresentationMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Text(store.settings.mode.explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Pacing") {
                settingsSlider("Words per minute", value: $store.settings.wordsPerMinute, range: 80...240) {
                    "\(Int($0))"
                }
                settingsSlider("Scroll smoothness", value: $store.settings.scrollSmoothness, range: 0.1...1) {
                    "\(Int($0 * 100))%"
                }
                settingsSlider("Alignment strictness", value: $store.settings.alignmentStrictness, range: 0.5...0.95) {
                    String(format: "%.2f", $0)
                }

                Text("Higher strictness reduces false jumps but may lag when you skip words.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Privacy & overlay") {
                Toggle(
                    "Screen-share stealth (hidden from Zoom, Teams, OBS)",
                    isOn: $store.settings.stealthMode
                )
                Toggle(
                    "Click-through (hover the top edge to reveal controls)",
                    isOn: $store.settings.clickThrough
                )
            }

            Section("Display") {
                Picker("Target display", selection: $store.settings.targetDisplayID) {
                    Text("Automatic (notch display)").tag(UInt32?.none)

                    ForEach(displays.screens) { screen in
                        Text(screen.name + (screen.hasNotch ? " — Notch" : ""))
                            .tag(Optional(screen.id))
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Audio

@MainActor
private final class AudioTestModel: ObservableObject {
    @Published var isTestingMicrophone = false
    @Published var error: String?
}

private struct AudioSettingsView: View {

    @ObservedObject var appState: AppState
    @ObservedObject var store: AppSettingsStore
    @ObservedObject var permissions: PermissionsManager
    @ObservedObject var capture: AudioCaptureManager

    @StateObject private var testModel = AudioTestModel()

    var body: some View {
        Form {
            Section("Microphone") {
                Picker("Input device", selection: $store.settings.inputDeviceUID) {
                    Text("System Default").tag(String?.none)

                    ForEach(appState.availableInputDevices) { device in
                        Text(device.name).tag(Optional(device.id))
                    }
                }

                HStack(spacing: 12) {
                    Text("Level")
                        .frame(width: 60, alignment: .leading)
                    LevelMeterView(level: capture.level, isActive: capture.isRunning)
                    Text(capture.isSpeaking ? "Speech" : "—")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)

                    Button(testModel.isTestingMicrophone ? "Stop Test" : "Test") {
                        toggleMicrophoneTest()
                    }
                    .controlSize(.small)
                    .disabled(appState.isPresenting)
                }

                if let error = testModel.error {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                Text("The meter is live while listening. Input changes rebuild the audio tap automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Recognition") {
                Picker("Language", selection: $store.settings.speechLocaleIdentifier) {
                    ForEach(localeIdentifiers, id: \.self) { identifier in
                        Text(displayName(for: identifier)).tag(identifier)
                    }
                }

                settingsSlider("Session rollover", value: $store.settings.sessionRolloverSeconds, range: 40...55) {
                    "\(Int($0)) s"
                }

                Text("Requests roll over during a pause before Apple's ~60-second limit.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                settingsSlider("VAD sensitivity", value: $store.settings.vadSensitivity, range: 0...1) {
                    "\(Int($0 * 100))%"
                }
            }

            Section("Permissions") {
                PermissionStatusRow(
                    title: "Microphone",
                    state: permissions.snapshot.microphone,
                    request: { Task { await permissions.requestMicrophone() } },
                    openSettings: { permissions.openMicrophoneSettings() }
                )

                PermissionStatusRow(
                    title: "Speech Recognition",
                    state: permissions.snapshot.speechRecognition,
                    request: { Task { await permissions.requestSpeechRecognition() } },
                    openSettings: { permissions.openSpeechSettings() }
                )

                HStack {
                    Text("On-device dictation")
                    Spacer()
                    Text(permissions.snapshot.onDeviceRecognition ? "Available" : "Not available")
                        .foregroundStyle(permissions.snapshot.onDeviceRecognition ? .green : .orange)

                    Button("Open Settings") {
                        permissions.openKeyboardSettings()
                    }
                    .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            appState.refreshAudioDevices()
            permissions.refresh()
        }
        .onDisappear {
            guard testModel.isTestingMicrophone else { return }
            testModel.isTestingMicrophone = false
            if !appState.isPresenting {
                capture.stop()
            }
        }
        .onChange(of: appState.isPresenting) { _, presenting in
            // A presentation owns the microphone once it starts.
            if presenting, testModel.isTestingMicrophone {
                testModel.isTestingMicrophone = false
            }
        }
    }

    private func toggleMicrophoneTest() {
        if testModel.isTestingMicrophone {
            testModel.isTestingMicrophone = false
            if !appState.isPresenting {
                capture.stop()
            }
            return
        }

        testModel.error = nil
        Task {
            do {
                try await capture.start()
                testModel.isTestingMicrophone = true
            } catch {
                testModel.error = error.localizedDescription
            }
        }
    }

    private var localeIdentifiers: [String] {
        var identifiers = SFSpeechRecognizer.supportedLocales()
            .map(\.identifier)
            .sorted()

        if !identifiers.contains(store.settings.speechLocaleIdentifier) {
            identifiers.insert(store.settings.speechLocaleIdentifier, at: 0)
        }
        return identifiers
    }

    private func displayName(for identifier: String) -> String {
        Locale.current.localizedString(forIdentifier: identifier) ?? identifier
    }
}

// MARK: - Shortcuts

private struct HotkeySettingsView: View {

    @ObservedObject var appState: AppState
    @ObservedObject var store: AppSettingsStore

    var body: some View {
        Form {
            Section("Global shortcuts") {
                ForEach(HotkeyAction.allCases, id: \.self) { action in
                    HStack {
                        Text(action.displayName)
                        Spacer()
                        HotkeyRecorderView(
                            hotkey: Binding(
                                get: { store.settings.hotkey(for: action) },
                                set: { store.settings.setHotkey($0, for: action) }
                            ),
                            hotkeyManager: appState.hotkeys
                        )
                    }
                }

                Button("Reset to defaults") {
                    store.settings.hotkeys = HotkeyAction.defaultBindings
                }
            }

            Section {
                Text("Carbon hotkeys work while Keynote, PowerPoint, or a browser has focus. No Accessibility permission is required.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let warning = appState.hotkeyWarning {
                    Text(warning)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Advanced

@MainActor
private final class ResetSettingsModel: ObservableObject {
    @Published var showResetConfirmation = false
}

private struct AdvancedSettingsView: View {

    @ObservedObject var appState: AppState
    @ObservedObject var store: AppSettingsStore
    @ObservedObject var permissions: PermissionsManager

    @StateObject private var resetModel = ResetSettingsModel()

    var body: some View {
        Form {
            Section("Storage") {
                LabeledContent("Scripts", value: appState.scriptStore.storageURL.path)

                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([appState.scriptStore.storageURL])
                }
            }

            Section("Diagnostics") {
                LabeledContent(
                    "On-device recognition",
                    value: permissions.snapshot.onDeviceRecognition ? "Available" : "Unavailable"
                )
                LabeledContent("Microphone", value: permissions.snapshot.microphone.displayName)
                LabeledContent("Speech recognition", value: permissions.snapshot.speechRecognition.displayName)
                LabeledContent("Version", value: versionText)
            }

            Section("Maintenance") {
                Button("Open onboarding checklist") {
                    appState.showOnboarding()
                }
                Button("Reset all settings", role: .destructive) {
                    resetModel.showResetConfirmation = true
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            permissions.refresh()
        }
        .confirmationDialog(
            "Reset all settings?",
            isPresented: $resetModel.showResetConfirmation
        ) {
            Button("Reset All Settings", role: .destructive) {
                store.resetToDefaults()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Appearance, behavior, audio, and shortcut preferences return to their defaults. Your scripts are kept.")
        }
    }

    private var versionText: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
            ?? SubtleCore.version
        guard let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String,
              !build.isEmpty,
              build != short
        else { return short }
        return "\(short) (\(build))"
    }
}

// MARK: - Shared components

private struct PermissionStatusRow: View {

    let title: String
    let state: PermissionState
    let request: () -> Void
    let openSettings: () -> Void

    var body: some View {
        HStack {
            Text(title)
            Spacer()

            Text(state.displayName)
                .font(.caption)
                .foregroundStyle(color)

            if !state.isGranted {
                Button(state == .notDetermined ? "Grant" : "Open Settings") {
                    if state == .notDetermined {
                        request()
                    } else {
                        openSettings()
                    }
                }
                .controlSize(.small)
            }
        }
    }

    private var color: Color {
        if state.isGranted { return .green }
        return state == .notDetermined ? .orange : .red
    }
}

@ViewBuilder
private func settingsSlider(
    _ title: String,
    value: Binding<Double>,
    range: ClosedRange<Double>,
    format: @escaping (Double) -> String
) -> some View {
    HStack(spacing: 12) {
        Text(title)
            .frame(width: 150, alignment: .leading)

        Slider(value: value, in: range)

        Text(format(value.wrappedValue))
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(.secondary)
            .frame(width: 62, alignment: .trailing)
    }
}

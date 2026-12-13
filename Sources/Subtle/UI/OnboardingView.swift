import SwiftUI
import SubtleCore

@MainActor
final class OnboardingModel: ObservableObject {
    @Published var isTestingMicrophone = false
    @Published var microphoneError: String?
}

struct OnboardingView: View {

    @ObservedObject var appState: AppState
    @ObservedObject private var permissions: PermissionsManager
    @ObservedObject private var capture: AudioCaptureManager
    @StateObject private var model = OnboardingModel()

    init(appState: AppState) {
        _appState = ObservedObject(wrappedValue: appState)
        _permissions = ObservedObject(wrappedValue: appState.permissions)
        _capture = ObservedObject(wrappedValue: appState.speechEngine.capture)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    permissionRow(
                        icon: "mic.fill",
                        title: "Microphone",
                        detail: "Subtle listens only while you present. Audio is never recorded or stored.",
                        state: permissions.snapshot.microphone,
                        request: { Task { await permissions.requestMicrophone() } },
                        openSettings: { permissions.openMicrophoneSettings() }
                    )

                    permissionRow(
                        icon: "waveform",
                        title: "Speech Recognition",
                        detail: "Apple's on-device recognizer aligns your spoken words with the script.",
                        state: permissions.snapshot.speechRecognition,
                        request: { Task { await permissions.requestSpeechRecognition() } },
                        openSettings: { permissions.openSpeechSettings() }
                    )

                    onDeviceRow
                    microphoneTest
                }
            }

            footer
        }
        .padding(26)
        .frame(minWidth: 620, minHeight: 540)
        .onAppear {
            permissions.refresh()
        }
        .onDisappear {
            stopMicrophoneTest()
        }
        .onChange(of: appState.isPresenting) { _, isPresenting in
            // A presentation started by hotkey owns the microphone now. Drop
            // the test state without stopping the capture it depends on.
            if isPresenting, model.isTestingMicrophone {
                model.isTestingMicrophone = false
            }
        }
    }

    // MARK: - Header and footer

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "text.alignleft")
                .font(.system(size: 26, weight: .semibold))
                .frame(width: 54, height: 54)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.accentColor.opacity(0.14))
                )

            VStack(alignment: .leading, spacing: 4) {
                Text("Welcome to Subtle")
                    .font(.system(size: 26, weight: .bold, design: .rounded))

                Text("A 100% offline teleprompter that lives in your MacBook notch.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Refresh") {
                permissions.refresh()
            }

            Spacer()

            Button(permissions.snapshot.isReady ? "Continue" : "Continue with fallback modes") {
                stopMicrophoneTest()
                appState.completeOnboarding()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: - Rows

    private func permissionRow(
        icon: String,
        title: String,
        detail: String,
        state: PermissionState,
        request: @escaping () -> Void,
        openSettings: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 5) {
                Text(state.displayName)
                    .font(.caption)
                    .foregroundStyle(stateColor(state))

                if state.isGranted {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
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
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.secondary.opacity(0.06))
        )
    }

    private var onDeviceRow: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "brain.head.profile")
                .font(.system(size: 16, weight: .medium))
                .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 3) {
                Text("On-device dictation")
                    .font(.headline)
                Text("Subtle forces offline recognition. Download the language in System Settings › Keyboard › Dictation if it is missing.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 5) {
                Text(permissions.snapshot.onDeviceRecognition ? "Available" : "Not available")
                    .font(.caption)
                    .foregroundStyle(permissions.snapshot.onDeviceRecognition ? .green : .orange)

                if !permissions.snapshot.onDeviceRecognition {
                    Button("Open Settings") {
                        permissions.openKeyboardSettings()
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.secondary.opacity(0.06))
        )
    }

    private var microphoneTest: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button(model.isTestingMicrophone ? "Stop Test" : "Test Microphone") {
                    if model.isTestingMicrophone {
                        stopMicrophoneTest()
                    } else {
                        startMicrophoneTest()
                    }
                }
                .disabled(appState.isPresenting)

                LevelMeterView(level: capture.level, isActive: model.isTestingMicrophone)

                Text(capture.isSpeaking ? "Hearing speech" : "Waiting…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 100, alignment: .leading)
            }

            if let error = model.microphoneError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Text("VAD, fixed-WPM, and manual modes work even without speech recognition.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 4)
    }

    // MARK: - Actions

    private func startMicrophoneTest() {
        model.microphoneError = nil
        Task {
            do {
                try await capture.start()
                model.isTestingMicrophone = true
                permissions.refresh()
            } catch {
                model.microphoneError = error.localizedDescription
            }
        }
    }

    private func stopMicrophoneTest() {
        guard model.isTestingMicrophone else { return }
        model.isTestingMicrophone = false

        // Never tear down audio that an active presentation is using.
        guard !appState.isPresenting else { return }
        capture.stop()
    }

    private func stateColor(_ state: PermissionState) -> Color {
        if state.isGranted { return .green }
        return state == .notDetermined ? .orange : .red
    }
}

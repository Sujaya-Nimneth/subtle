import AppKit
import AVFoundation
import Combine
import Speech

enum PermissionState: String, Equatable {
    case authorized
    case denied
    case restricted
    case notDetermined

    var displayName: String {
        switch self {
        case .authorized: return "Granted"
        case .denied: return "Denied"
        case .restricted: return "Restricted"
        case .notDetermined: return "Not requested"
        }
    }

    var isGranted: Bool { self == .authorized }
}

struct PermissionsSnapshot: Equatable {
    var microphone: PermissionState = .notDetermined
    var speechRecognition: PermissionState = .notDetermined
    var onDeviceRecognition: Bool = false
    var localeIdentifier: String = "en-US"

    var isReady: Bool {
        microphone.isGranted && speechRecognition.isGranted && onDeviceRecognition
    }
}

/// Microphone, speech-recognition, and on-device availability checks with
/// direct deep links into System Settings.
@MainActor
final class PermissionsManager: ObservableObject {

    @Published private(set) var snapshot = PermissionsSnapshot()

    private var localeIdentifier: String

    init(localeIdentifier: String = "en-US") {
        self.localeIdentifier = localeIdentifier
        refresh()
    }

    func refresh() {
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier))
        snapshot = PermissionsSnapshot(
            microphone: Self.microphoneState,
            speechRecognition: Self.speechState,
            onDeviceRecognition: recognizer?.supportsOnDeviceRecognition ?? false,
            localeIdentifier: localeIdentifier
        )
    }

    func updateLocale(_ identifier: String) {
        guard identifier != localeIdentifier else { return }
        localeIdentifier = identifier
        refresh()
    }

    func requestMicrophone() async {
        _ = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }
        refresh()
    }

    func requestSpeechRecognition() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            SFSpeechRecognizer.requestAuthorization { _ in
                continuation.resume()
            }
        }
        refresh()
    }

    // MARK: - System Settings deep links

    func openMicrophoneSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
    }

    func openSpeechSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition")
    }

    func openKeyboardSettings() {
        open("x-apple.systempreferences:com.apple.Keyboard-Settings.extension")
    }

    private func open(_ string: String) {
        guard let url = URL(string: string) else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Status mapping

    private static var microphoneState: PermissionState {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .authorized
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        @unknown default: return .denied
        }
    }

    private static var speechState: PermissionState {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return .authorized
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        @unknown default: return .denied
        }
    }
}

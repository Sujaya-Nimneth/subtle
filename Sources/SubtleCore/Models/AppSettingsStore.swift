import Combine
import Foundation

/// Observable wrapper around `AppSettings` persisted in `UserDefaults`.
@MainActor
public final class AppSettingsStore: ObservableObject {

    @Published public var settings: AppSettings {
        didSet { scheduleSave() }
    }

    @Published public private(set) var lastError: String?

    private let defaults: UserDefaults
    private let key: String
    private var saveTask: Task<Void, Never>?

    public init(defaults: UserDefaults = .standard, key: String = "Subtle.settings.v1") {
        self.defaults = defaults
        self.key = key

        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            self.settings = decoded
        } else {
            self.settings = .default
        }
    }

    public func saveNow() {
        saveTask?.cancel()
        do {
            let data = try JSONEncoder().encode(settings)
            defaults.set(data, forKey: key)
            lastError = nil
        } catch {
            lastError = "Could not save settings: \(error.localizedDescription)"
        }
    }

    public func resetToDefaults() {
        settings = .default
        saveNow()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }
}

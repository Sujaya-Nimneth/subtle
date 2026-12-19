import Combine
import Foundation

/// Observable wrapper around `ScriptLibrary` for SwiftUI.
///
/// Mutations are autosaved with a short debounce so typing in the editor does
/// not write to disk on every keystroke. Call `saveNow()` when the app is about
/// to terminate.
@MainActor
public final class ScriptStore: ObservableObject {

    @Published public private(set) var library: ScriptLibrary
    @Published public private(set) var lastError: String?

    public let storageURL: URL
    private let fileManager: FileManager
    private var loadFailed = false
    private var saveTask: Task<Void, Never>?

    public init(fileURL: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        let url = fileURL ?? ScriptLibrary.defaultStorageURL(fileManager: fileManager)
        self.storageURL = url
        self.library = ScriptLibrary()
        reload()
    }

    public var scripts: [Script] { library.scripts }
    public var selectedScript: Script? { library.selectedScript }
    public var selectedScriptID: UUID? { library.selectedScriptID }

    // MARK: - Mutations

    public func select(_ id: UUID?) {
        library.select(id)
        scheduleSave()
    }

    @discardableResult
    public func createScript(title: String = "Untitled", body: String = "") -> Script {
        let script = library.createScript(title: title, body: body)
        scheduleSave()
        return script
    }

    public func updateScript(id: UUID, title: String? = nil, body: String? = nil) {
        if library.updateScript(id: id, title: title, body: body) {
            scheduleSave()
        }
    }

    public func deleteScript(id: UUID) {
        if library.deleteScript(id: id) {
            scheduleSave()
        }
    }

    @discardableResult
    public func duplicateScript(id: UUID) -> Script? {
        let copy = library.duplicateScript(id: id)
        if copy != nil { scheduleSave() }
        return copy
    }

    @discardableResult
    public func importScript(from url: URL) throws -> Script {
        let script = try library.importScript(from: url)
        scheduleSave()
        return script
    }

    public func reload() {
        do {
            library = try ScriptLibrary.loadPreservingOriginal(from: storageURL, fileManager: fileManager)
            loadFailed = false
            lastError = nil
        } catch {
            loadFailed = true
            lastError = "Unable to read or back up scripts. Saving disabled: \(error.localizedDescription)"
        }
    }

    // MARK: - Saving

    public func saveNow() {
        saveTask?.cancel()
        guard !loadFailed else { return }
        do {
            try library.save(to: storageURL, fileManager: fileManager)
            lastError = nil
        } catch {
            lastError = "Could not save scripts: \(error.localizedDescription)"
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }
}

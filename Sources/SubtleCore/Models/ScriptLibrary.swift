import Foundation

public enum ScriptLibraryError: LocalizedError, Equatable {
    case unreadableFile(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableFile(let name):
            return "“\(name)” could not be read as a text script."
        }
    }
}

/// The complete local script library, persisted as JSON in Application Support.
///
/// This type is a pure value type with synchronous file operations, which makes
/// it straightforward to test and to call from the UI wrapper (`ScriptStore`).
public struct ScriptLibrary: Equatable {

    public private(set) var scripts: [Script]
    public var selectedScriptID: UUID?

    public init(scripts: [Script] = [], selectedScriptID: UUID? = nil) {
        self.scripts = scripts
        if let selectedScriptID, scripts.contains(where: { $0.id == selectedScriptID }) {
            self.selectedScriptID = selectedScriptID
        } else {
            self.selectedScriptID = scripts.first?.id
        }
    }

    public var selectedScript: Script? {
        scripts.first { $0.id == selectedScriptID }
    }

    public var isEmpty: Bool { scripts.isEmpty }

    // MARK: - Mutations

    @discardableResult
    public mutating func createScript(
        title: String = "Untitled",
        body: String = "",
        now: Date = Date()
    ) -> Script {
        let script = Script(title: Self.normalizedTitle(title), body: body, createdAt: now)
        scripts.insert(script, at: 0)
        selectedScriptID = script.id
        return script
    }

    @discardableResult
    public mutating func updateScript(
        id: UUID,
        title: String? = nil,
        body: String? = nil,
        now: Date = Date()
    ) -> Bool {
        guard let index = scripts.firstIndex(where: { $0.id == id }) else { return false }
        var script = scripts[index]
        var changed = false

        if let title, title != script.title {
            script.title = Self.normalizedTitle(title)
            changed = true
        }
        if let body, body != script.body {
            script.body = body
            changed = true
        }
        if changed {
            script.updatedAt = now
            scripts[index] = script
        }
        return true
    }

    @discardableResult
    public mutating func deleteScript(id: UUID) -> Bool {
        guard let index = scripts.firstIndex(where: { $0.id == id }) else { return false }
        scripts.remove(at: index)
        if selectedScriptID == id {
            selectedScriptID = scripts.first?.id
        }
        return true
    }

    @discardableResult
    public mutating func duplicateScript(id: UUID, now: Date = Date()) -> Script? {
        guard let original = scripts.first(where: { $0.id == id }) else { return nil }
        let copy = Script(
            title: Self.normalizedTitle(original.displayTitle + " Copy"),
            body: original.body,
            createdAt: now
        )
        scripts.insert(copy, at: 0)
        selectedScriptID = copy.id
        return copy
    }

    public mutating func select(_ id: UUID?) {
        if let id {
            guard scripts.contains(where: { $0.id == id }) else { return }
            selectedScriptID = id
        } else {
            selectedScriptID = nil
        }
    }

    @discardableResult
    public mutating func importScript(
        contents: String,
        title: String,
        now: Date = Date()
    ) -> Script {
        createScript(title: title, body: contents, now: now)
    }

    @discardableResult
    public mutating func importScript(from url: URL, now: Date = Date()) throws -> Script {
        guard let data = try? Data(contentsOf: url) else {
            throw ScriptLibraryError.unreadableFile(url.lastPathComponent)
        }

        let encodings: [String.Encoding] = [
            .utf8, .utf16, .utf16LittleEndian, .utf16BigEndian,
            .isoLatin1, .macOSRoman
        ]
        guard let text = encodings.lazy.compactMap({ String(data: data, encoding: $0) }).first else {
            throw ScriptLibraryError.unreadableFile(url.lastPathComponent)
        }

        let title = url.deletingPathExtension().lastPathComponent
        return importScript(contents: text, title: title, now: now)
    }

    // MARK: - Persistence

    private struct LibraryEnvelope: Codable {
        var version: Int
        var scripts: [Script]
        var selectedScriptID: UUID?
    }

    /// `~/Library/Application Support/Subtle/scripts.json`
    /// (inside the sandbox container when the app is sandboxed).
    public static func defaultStorageURL(fileManager: FileManager = .default) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("Subtle", isDirectory: true)
            .appendingPathComponent("scripts.json", isDirectory: false)
    }

    /// Loads the library, recovering gracefully from a missing or corrupt file.
    ///
    /// A corrupt file is copied to `scripts.corrupt-<timestamp>.json` so the
    /// user's text is never destroyed; the app then starts with the welcome
    /// script rather than crashing.
    public static func load(
        from url: URL,
        fileManager: FileManager = .default,
        now: Date = Date()
    ) -> ScriptLibrary {
        (try? loadPreservingOriginal(from: url, fileManager: fileManager, now: now)) ?? defaultLibrary(now: now)
    }

    // Stores must not autosave a fallback library over an unreadable or unbacked original.
    static func loadPreservingOriginal(
        from url: URL, fileManager: FileManager, now: Date = Date()
    ) throws -> ScriptLibrary {
        guard fileManager.fileExists(atPath: url.path) else {
            return defaultLibrary(now: now)
        }

        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let envelope = try? decoder.decode(LibraryEnvelope.self, from: data) {
            return ScriptLibrary(scripts: envelope.scripts, selectedScriptID: envelope.selectedScriptID)
        }

        // Accept a bare array from an early development format.
        if let legacyScripts = try? decoder.decode([Script].self, from: data) {
            return ScriptLibrary(scripts: legacyScripts, selectedScriptID: legacyScripts.first?.id)
        }

        try backupCorruptFile(at: url, fileManager: fileManager)
        return defaultLibrary(now: now)
    }

    public func save(to url: URL, fileManager: FileManager = .default) throws {
        try fileManager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let envelope = LibraryEnvelope(
            version: 1,
            scripts: scripts,
            selectedScriptID: selectedScriptID
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(envelope)
        try data.write(to: url, options: .atomic)
    }

    private static func backupCorruptFile(at url: URL, fileManager: FileManager) throws {
        let stamp = ISO8601DateFormatter()
            .string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
        let backup = url.deletingLastPathComponent()
            .appendingPathComponent("scripts.corrupt-\(stamp).json")
        try fileManager.copyItem(at: url, to: backup)
    }

    // MARK: - Defaults

    public static func defaultLibrary(now: Date = Date()) -> ScriptLibrary {
        let welcome = Script(
            title: "Welcome to Subtle",
            body: welcomeScriptBody,
            createdAt: now
        )
        return ScriptLibrary(scripts: [welcome], selectedScriptID: welcome.id)
    }

    public static let welcomeScriptBody = """
    # Welcome to Subtle

    This teleprompter follows your voice, entirely on this Mac.

    [PAUSE]

    Paste or import your own script from the menu bar, then press Start Listening.

    // Everything here is processed offline. No network, no accounts.
    """

    private static func normalizedTitle(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled" : trimmed
    }
}

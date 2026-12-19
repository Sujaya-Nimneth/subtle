import Foundation
import SubtleCore

/// Behavioral scenarios for script storage, settings, and hotkeys.
public enum ModelsScenarios {

    public static func metadata() throws {
        try expect(!SubtleCore.version.isEmpty)
        try expectEqual(SubtleCore.bundleIdentifier, "com.sujaya.subtle")
        try expectEqual(SubtleCore.displayName, "Subtle")
    }

    public static func legacyAndSelection() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("scripts.json")
        let scripts = [Script(title: "One"), Script(title: "Two")]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(scripts).write(to: file)
        var library = ScriptLibrary.load(from: file)
        try expectEqual(library.selectedScriptID, scripts[0].id)
        library.select(scripts[1].id)
        try library.save(to: file)
        try expectEqual(ScriptLibrary.load(from: file).selectedScriptID, scripts[1].id)
        let envelope = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        try expectEqual(envelope?["version"] as? Int, 1)
    }

    public static func malformedSettings() throws {
        let data = Data(#"{"fontSize":"bad","wordsPerMinute":180,"stealthMode":8,"mode":"manual"}"#.utf8)
        let settings = try JSONDecoder().decode(AppSettings.self, from: data)
        try expectEqual(settings.fontSize, AppSettings.default.fontSize)
        try expect(settings.stealthMode)
        try expectEqual(settings.wordsPerMinute, 180)
        try expectEqual(settings.mode, .manual)
    }

    // MARK: - Script statistics

    public static func scriptStatistics() throws {
        let script = Script(title: "Test", body: "Hello world. This is a test.")
        try expectEqual(script.wordCount, 6, "word count")
        try expectEqual(script.characterCount, 28, "character count")
        try expectEqual(script.estimatedDuration(wordsPerMinute: 120), 3.0, "duration")
        try expectEqual(script.estimatedDurationString(wordsPerMinute: 120), "0:03")
        try expectEqual(script.displayTitle, "Test")
        try expectEqual(Script(title: "   ").displayTitle, "Untitled")
        try expect(Script(body: "  \n ").isEmpty, "whitespace body should be empty")
    }

    public static func scriptStatisticsFormatting() throws {
        let statistics = ScriptStatistics.measure("Hello world. This is a test.")
        try expectEqual(statistics.wordCount, 6)
        try expectEqual(statistics.characterCount, 28)
        try expectEqual(statistics.estimatedDurationString(wordsPerMinute: 120), "0:03")

        try expectEqual(ScriptStatistics.formatDuration(0), "0:00")
        try expectEqual(ScriptStatistics.formatDuration(59.6), "1:00")
        try expectEqual(ScriptStatistics.formatDuration(3725), "1:02:05")

        let longer = ScriptStatistics(wordCount: 240, characterCount: 1_200)
        try expectEqual(longer.estimatedDuration(wordsPerMinute: 120), 120)
        try expectEqual(longer.estimatedDurationString(wordsPerMinute: 120), "2:00")
    }

    // MARK: - Script library

    public static func libraryCRUD() throws {
        var library = ScriptLibrary()
        try expect(library.isEmpty)
        try expect(library.selectedScriptID == nil)

        let first = library.createScript(title: "First", body: "one two")
        try expectEqual(library.scripts.count, 1)
        try expectEqual(library.selectedScriptID, first.id)

        let second = library.createScript(title: "Second", body: "three four")
        try expectEqual(library.scripts.count, 2)
        try expectEqual(library.scripts.first?.id, second.id, "newest script should be first")
        try expectEqual(library.selectedScriptID, second.id)

        try expect(library.updateScript(id: first.id, title: "Renamed", body: "five six"))
        try expectEqual(
            library.scripts.first(where: { $0.id == first.id })?.title,
            "Renamed"
        )

        let copy = library.duplicateScript(id: first.id)
        try expect(copy != nil, "duplicate should succeed")
        try expectEqual(library.scripts.count, 3)
        try expectEqual(library.selectedScriptID, copy?.id)
        try expectEqual(copy?.title, "Renamed Copy")

        try expect(library.deleteScript(id: second.id))
        try expectEqual(library.scripts.count, 2)

        library.select(first.id)
        try expectEqual(library.selectedScript?.id, first.id)

        try expect(library.deleteScript(id: first.id))
        try expect(library.selectedScriptID != nil, "selection should move to a remaining script")

        try expect(!library.deleteScript(id: UUID()), "deleting a missing script returns false")
        try expect(!library.updateScript(id: UUID(), body: "x"), "updating a missing script returns false")
    }

    public static func libraryUpdateTimestamp() throws {
        var library = ScriptLibrary()
        let created = Date(timeIntervalSince1970: 100)
        let script = library.createScript(title: "A", body: "one", now: created)

        let updated = Date(timeIntervalSince1970: 200)
        try expect(library.updateScript(id: script.id, body: "two", now: updated))
        let afterUpdate = library.scripts.first(where: { $0.id == script.id })
        try expectEqual(afterUpdate?.body, "two")
        try expect(abs((afterUpdate?.updatedAt.timeIntervalSince1970 ?? 0) - 200) < 0.001)

        // Updating with identical content must not touch the timestamp.
        try expect(library.updateScript(id: script.id, body: "two", now: Date(timeIntervalSince1970: 300)))
        let unchanged = library.scripts.first(where: { $0.id == script.id })
        try expect(abs((unchanged?.updatedAt.timeIntervalSince1970 ?? 0) - 200) < 0.001)
    }

    public static func libraryPersistenceRoundTrip() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("scripts.json")

        var library = ScriptLibrary()
        let alpha = library.createScript(
            title: "Alpha",
            body: "one two three",
            now: Date(timeIntervalSince1970: 1_000)
        )
        let beta = library.createScript(
            title: "Beta",
            body: "four five",
            now: Date(timeIntervalSince1970: 2_000)
        )
        library.select(alpha.id)

        try library.save(to: url)
        try expect(FileManager.default.fileExists(atPath: url.path), "library file should exist")

        let loaded = ScriptLibrary.load(from: url)
        try expectEqual(loaded.scripts.map(\.id), [beta.id, alpha.id], "script order")
        try expectEqual(loaded.selectedScriptID, alpha.id)
        try expectEqual(
            loaded.scripts.first(where: { $0.id == alpha.id })?.body,
            "one two three"
        )
        let alphaDate = loaded.scripts.first(where: { $0.id == alpha.id })?.createdAt
        try expect(alphaDate != nil)
        try expect(abs((alphaDate?.timeIntervalSince1970 ?? 0) - 1_000) < 0.01)
    }

    public static func libraryCorruptedFileRecovery() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("scripts.json")

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("this is not json".utf8).write(to: url)

        let loaded = ScriptLibrary.load(from: url)
        try expectEqual(loaded.scripts.count, 1)
        try expectEqual(loaded.scripts.first?.title, "Welcome to Subtle")

        let contents = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        try expect(
            contents.contains(where: { $0.contains("corrupt") }),
            "corrupt file should be preserved as a backup"
        )
    }

    public static func libraryDefaultContent() throws {
        let library = ScriptLibrary.defaultLibrary()
        try expectEqual(library.scripts.count, 1)
        try expectEqual(library.selectedScript?.title, "Welcome to Subtle")
        try expect((library.selectedScript?.wordCount ?? 0) > 20, "welcome script should have real content")
    }

    public static func libraryImport() throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let file = directory.appendingPathComponent("Talk.md")
        try "# Heading\nHello world".write(to: file, atomically: true, encoding: .utf8)

        var library = ScriptLibrary()
        let imported = try library.importScript(from: file)
        try expectEqual(imported.title, "Talk")
        try expectEqual(imported.body, "# Heading\nHello world")
        try expectEqual(library.selectedScriptID, imported.id)

        var threw = false
        do {
            _ = try library.importScript(from: directory.appendingPathComponent("missing.txt"))
        } catch {
            threw = true
        }
        try expect(threw, "missing file should throw")
    }

    // MARK: - Settings

    public static func settingsDefaults() throws {
        let settings = AppSettings.default
        try expectEqual(settings.mode, .voiceSync)
        try expectEqual(settings.wordsPerMinute, 140)
        try expect(settings.stealthMode, "stealth mode is on by default")
        try expect(!settings.mirrorMode)
        try expectEqual(settings.hotkeys.count, HotkeyAction.allCases.count)
        try expectEqual(settings.hotkey(for: .toggleOverlay).displayString, "⌥⇧T")
        try expectEqual(settings.hotkey(for: .startPause).displayString, "⌥⇧Space")
        try expectEqual(settings.hotkey(for: .nudgeUp).displayString, "⌥⇧↑")
        try expectEqual(settings.speechLocaleIdentifier, "en-US")
        try expect(
            settings.sessionRolloverSeconds >= 45 && settings.sessionRolloverSeconds <= 50,
            "rollover should sit in the safe 45–50 second window"
        )
    }

    public static func settingsRoundTrip() throws {
        var settings = AppSettings.default
        settings.fontSize = 42
        settings.mode = .manual
        settings.stealthMode = false
        settings.targetDisplayID = 12_345
        settings.inputDeviceUID = "device-1"
        settings.setHotkey(
            Hotkey(keyCode: 1, modifiers: [.command, .option], displayKey: "A"),
            for: .reset
        )

        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        try expectEqual(decoded, settings)
    }

    public static func settingsPartialDecode() throws {
        let json = Data(#"{"fontSize": 40, "mode": "manual", "futureSetting": true}"#.utf8)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: json)
        try expectEqual(decoded.fontSize, 40)
        try expectEqual(decoded.mode, .manual)
        try expectEqual(decoded.wordsPerMinute, AppSettings.default.wordsPerMinute)
        try expect(decoded.stealthMode, "missing booleans fall back to defaults")
        try expectEqual(decoded.hotkeys.count, HotkeyAction.allCases.count)
    }

    public static func settingsUnknownModeFallsBack() throws {
        let json = Data(#"{"mode": "telepathy"}"#.utf8)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: json)
        try expectEqual(decoded.mode, .voiceSync)
    }

    public static func settingsClamping() throws {
        var settings = AppSettings.default
        settings.fontSize = 500
        settings.wordsPerMinute = 10
        settings.backgroundOpacity = 2
        settings.textColorHex = "nope"
        settings.sessionRolloverSeconds = 500
        settings.alignmentStrictness = 2

        let normalized = settings.normalized()
        try expectEqual(normalized.fontSize, 96)
        try expectEqual(normalized.wordsPerMinute, 60)
        try expectEqual(normalized.backgroundOpacity, 1)
        try expectEqual(normalized.textColorHex, "#FFFFFF")
        try expectEqual(normalized.sessionRolloverSeconds, 55)
        try expectEqual(normalized.alignmentStrictness, 0.95)
    }

    // MARK: - Hotkeys

    public static func hotkeyCodableAndDisplay() throws {
        let modifiers: HotkeyModifiers = [.command, .option, .shift]
        try expectEqual(modifiers.displayString, "⌥⇧⌘")

        let encodedModifiers = try JSONEncoder().encode(modifiers)
        let decodedModifiers = try JSONDecoder().decode(HotkeyModifiers.self, from: encodedModifiers)
        try expectEqual(decodedModifiers, modifiers)

        let hotkey = Hotkey(keyCode: 17, modifiers: [.option, .shift], displayKey: "T")
        try expectEqual(hotkey.displayString, "⌥⇧T")
        let encodedHotkey = try JSONEncoder().encode(hotkey)
        let decodedHotkey = try JSONDecoder().decode(Hotkey.self, from: encodedHotkey)
        try expectEqual(decodedHotkey, hotkey)

        let keys: [HotkeyAction: UInt32] = [
            .toggleOverlay: 17, .startPause: 49, .reset: 15, .nudgeUp: 126, .nudgeDown: 125, .switchMode: 46
        ]
        for action in HotkeyAction.allCases {
            try expectEqual(keys[action], action.defaultHotkey.keyCode)
            try expectEqual(action.defaultHotkey.modifiers, [.option, .shift])
        }
        let bindings = HotkeyAction.defaultBindings
        try expectEqual(bindings.count, HotkeyAction.allCases.count)
        try expectEqual(Set(bindings.values.map(\.keyCode)).count, HotkeyAction.allCases.count)
    }

    // MARK: - Helpers

    private static func makeTemporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("SubtleModelsTests-\(UUID().uuidString)", isDirectory: true)
    }
}

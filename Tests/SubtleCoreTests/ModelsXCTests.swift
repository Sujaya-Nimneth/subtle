#if canImport(XCTest)
import XCTest
import SubtleCoreTestSupport

final class ModelsXCTests: XCTestCase {

    func testScriptStatistics() throws {
        try ModelsScenarios.scriptStatistics()
    }

    func testScriptStatisticsFormatting() throws {
        try ModelsScenarios.scriptStatisticsFormatting()
    }

    func testLibraryCRUD() throws {
        try ModelsScenarios.libraryCRUD()
    }

    func testLibraryUpdateTimestamp() throws {
        try ModelsScenarios.libraryUpdateTimestamp()
    }

    func testLibraryPersistenceRoundTrip() throws {
        try ModelsScenarios.libraryPersistenceRoundTrip()
    }

    func testLibraryCorruptedFileRecovery() throws {
        try ModelsScenarios.libraryCorruptedFileRecovery()
    }

    func testLibraryDefaultContent() throws {
        try ModelsScenarios.libraryDefaultContent()
    }

    func testLibraryImport() throws {
        try ModelsScenarios.libraryImport()
    }

    func testSettingsDefaults() throws {
        try ModelsScenarios.settingsDefaults()
    }

    func testSettingsRoundTrip() throws {
        try ModelsScenarios.settingsRoundTrip()
    }

    func testSettingsPartialDecode() throws {
        try ModelsScenarios.settingsPartialDecode()
    }

    func testSettingsUnknownModeFallsBack() throws {
        try ModelsScenarios.settingsUnknownModeFallsBack()
    }

    func testSettingsClamping() throws {
        try ModelsScenarios.settingsClamping()
    }

    func testHotkeyCodableAndDisplay() throws {
        try ModelsScenarios.hotkeyCodableAndDisplay()
    }

    func testLegacyAndSelection() throws {
        try ModelsScenarios.legacyAndSelection()
    }

    func testMalformedSettings() throws {
        try ModelsScenarios.malformedSettings()
    }
}
#endif

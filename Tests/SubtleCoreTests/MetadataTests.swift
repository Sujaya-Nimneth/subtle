import Testing
@testable import SubtleCore

@Suite("Package metadata")
struct MetadataTests {
    @Test func versionMetadataIsPresent() {
        #expect(!SubtleCore.version.isEmpty)
        #expect(SubtleCore.bundleIdentifier == "com.sujaya.subtle")
        #expect(SubtleCore.displayName == "Subtle")
    }
}

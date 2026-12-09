#if canImport(XCTest)
import XCTest
import SubtleCore

final class MetadataTests: XCTestCase {
    func testVersionMetadataIsPresent() {
        XCTAssertFalse(SubtleCore.version.isEmpty)
        XCTAssertEqual(SubtleCore.bundleIdentifier, "com.sujaya.subtle")
        XCTAssertEqual(SubtleCore.displayName, "Subtle")
    }
}
#endif

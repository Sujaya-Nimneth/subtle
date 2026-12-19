#if canImport(XCTest)
import XCTest
import SubtleCoreTestSupport

final class MetadataTests: XCTestCase {

    func testMetadata() throws {
        try ModelsScenarios.metadata()
    }
}
#endif

import Foundation

/// A framework-agnostic failure so scenarios can run under both Swift Testing
/// (Command Line Tools) and XCTest (Xcode / CI).
struct TestFailure: Error, CustomStringConvertible {
    let message: String
    let file: StaticString
    let line: UInt

    var description: String { "\(file):\(line): \(message)" }
}

func expect(
    _ condition: @autoclosure () -> Bool,
    _ message: @autoclosure () -> String = "Expectation failed",
    file: StaticString = #filePath,
    line: UInt = #line
) throws {
    if !condition() {
        throw TestFailure(message: message(), file: file, line: line)
    }
}

func expectEqual<T: Equatable>(
    _ actual: @autoclosure () -> T,
    _ expected: @autoclosure () -> T,
    _ label: String = "value",
    file: StaticString = #filePath,
    line: UInt = #line
) throws {
    let actualValue = actual()
    let expectedValue = expected()
    if actualValue != expectedValue {
        throw TestFailure(
            message: "\(label): expected \(expectedValue), got \(actualValue)",
            file: file,
            line: line
        )
    }
}

import Darwin
import Foundation
import SubtleCoreTestSupport

/// Framework-free verification runner.
///
/// The Command Line Tools toolchain ships XCTest only as a runtime, so the
/// XCTest suite runs under Xcode and CI. This executable runs the same
/// behavioral scenarios locally, giving identical coverage without requiring
/// Xcode or any test framework.
let scenarios = ScenarioRegistry.all
guard !scenarios.isEmpty else {
    print("FAIL  No scenarios registered")
    exit(EXIT_FAILURE)
}
let startedAt = Date()
var failures = 0

for scenario in scenarios {
    do {
        try scenario.run()
        print("PASS  \(scenario.name)")
    } catch {
        failures += 1
        print("FAIL  \(scenario.name)")
        print("      \(error)")
    }
}

let elapsed = Date().timeIntervalSince(startedAt)
let passed = scenarios.count - failures
print("")
print("\(passed)/\(scenarios.count) checks passed in \(String(format: "%.3f", elapsed))s")

if failures > 0 {
    exit(EXIT_FAILURE)
}
exit(EXIT_SUCCESS)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Subtle",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "SubtleCore", targets: ["SubtleCore"]),
        // Exposed for the XCTest target in the XcodeGen project.
        .library(name: "SubtleCoreTestSupport", targets: ["SubtleCoreTestSupport"]),
        .executable(name: "Subtle", targets: ["Subtle"]),
        .executable(name: "SubtleVerification", targets: ["SubtleVerification"])
    ],
    targets: [
        // Pure-Foundation logic: text processing, alignment, models, persistence.
        // Deliberately free of AppKit/SwiftUI so it is fully unit-testable.
        .target(
            name: "SubtleCore",
            path: "Sources/SubtleCore"
        ),
        // Framework-agnostic behavioral scenarios shared by the XCTest suite
        // and the local verification runner.
        .target(
            name: "SubtleCoreTestSupport",
            dependencies: ["SubtleCore"],
            path: "Sources/SubtleCoreTestSupport"
        ),
        // AppKit + SwiftUI application shell.
        .executableTarget(
            name: "Subtle",
            dependencies: ["SubtleCore"],
            path: "Sources/Subtle"
        ),
        // Local, macro-free verification runner (works with Command Line Tools).
        .executableTarget(
            name: "SubtleVerification",
            dependencies: ["SubtleCoreTestSupport"],
            path: "Sources/SubtleVerification"
        ),
        // XCTest suite for Xcode and CI. The guarded imports keep the target
        // compiling (with zero tests) on Command Line Tools, where XCTest is
        // not available as a Swift module.
        .testTarget(
            name: "SubtleCoreTests",
            dependencies: ["SubtleCore", "SubtleCoreTestSupport"],
            path: "Tests/SubtleCoreTests"
        )
    ],
    // Stay in Swift 5 language mode for source compatibility with Swift 5.10
    // toolchains while still using the Swift 6 package manifest.
    swiftLanguageModes: [.v5]
)

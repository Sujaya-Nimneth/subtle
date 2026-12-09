// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Subtle",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "SubtleCore", targets: ["SubtleCore"]),
        .executable(name: "Subtle", targets: ["Subtle"])
    ],
    targets: [
        // Pure-Foundation logic: text processing, alignment, models, persistence.
        // Deliberately free of AppKit/SwiftUI so it is fully unit-testable.
        .target(
            name: "SubtleCore",
            path: "Sources/SubtleCore"
        ),
        // AppKit + SwiftUI application shell.
        .executableTarget(
            name: "Subtle",
            dependencies: ["SubtleCore"],
            path: "Sources/Subtle"
        ),
        .testTarget(
            name: "SubtleCoreTests",
            dependencies: ["SubtleCore"],
            path: "Tests/SubtleCoreTests"
        )
    ],
    // Stay in Swift 5 language mode for source compatibility with Swift 5.10
    // toolchains while still using the Swift 6 package manifest.
    swiftLanguageModes: [.v5]
)

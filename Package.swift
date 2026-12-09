// swift-tools-version: 5.10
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
    ]
)

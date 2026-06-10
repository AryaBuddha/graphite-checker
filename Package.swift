// swift-tools-version: 5.9
import PackageDescription

// Note: tests are a plain executable target (run with `swift run GraphiteCheckerTests`)
// because this machine has Command Line Tools only — no XCTest/Testing modules.
let package = Package(
    name: "GraphiteChecker",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "GraphiteCheckerCore",
            path: "Sources/GraphiteCheckerCore"
        ),
        .executableTarget(
            name: "GraphiteChecker",
            dependencies: ["GraphiteCheckerCore"],
            path: "Sources/GraphiteChecker"
        ),
        .executableTarget(
            name: "GraphiteCheckerTests",
            dependencies: ["GraphiteCheckerCore"],
            path: "Tests/GraphiteCheckerTests"
        ),
    ]
)

// swift-tools-version:5.9
import Foundation
import PackageDescription

let package = Package(
    name: "Dorso",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "DorsoCore", targets: ["DorsoCore"])
    ],
    dependencies: [
        .package(url: "https://github.com/pointfreeco/swift-composable-architecture", from: "1.10.0"),
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.9.4"),
    ],
    targets: [
        // Core logic library - testable, no main entry point
        .target(
            name: "DorsoCore",
            dependencies: [
                .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            path: "Sources",
            exclude: ["App", "Icons"],
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Vision"),
                .linkedFramework("CoreImage"),
                .linkedFramework("CoreMotion"),
                .linkedFramework("IOBluetooth"),
            ]
        ),
        // Executable target
        .executableTarget(
            name: "Dorso",
            dependencies: ["DorsoCore"],
            path: "Sources/App"
        ),
        // XCTest suite (needs Xcode)
        .testTarget(
            name: "DorsoTests",
            dependencies: [
                "DorsoCore",
                .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
            ],
            path: "Tests"
        ),
        // Swift Testing suite for Dorso+ logic (runs with the Command Line Tools alone)
        .testTarget(
            name: "DorsoPlusTests",
            dependencies: [
                "DorsoCore",
                .product(name: "ComposableArchitecture", package: "swift-composable-architecture"),
            ],
            path: "PlusTests"
        ),
    ]
)

// The Command Line Tools ship Swift Testing but not XCTest. Without Xcode, run
// `DORSO_SKIP_XCTEST=1 swift test` to build and run only DorsoPlusTests.
if ProcessInfo.processInfo.environment["DORSO_SKIP_XCTEST"] != nil {
    package.targets.removeAll { $0.name == "DorsoTests" }
}

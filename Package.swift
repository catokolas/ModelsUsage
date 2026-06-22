// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "ModelsUsage",
    platforms: [
        // macOS 14 (Sonoma) gives us modern SwiftUI: Window scenes,
        // MenuBarExtra, the Table API, observation niceties.
        .macOS(.v14),
    ],
    products: [
        .executable(name: "ModelsUsage", targets: ["ModelsUsage"]),
        .library(name: "ModelsUsageKit", targets: ["ModelsUsageKit"]),
    ],
    targets: [
        // Pure-data / I/O layer. No SwiftUI dependency, so the whole
        // layer is exercisable from `swift test` on the CLI.
        .target(
            name: "ModelsUsageKit",
            path: "Sources/ModelsUsageKit"
        ),
        // SwiftUI @main app. Depends on Kit. Open Package.swift in Xcode
        // to build/run the UI; `swift run ModelsUsage` works too but the
        // menu-bar / dock affordances come up cleaner from Xcode.
        .executableTarget(
            name: "ModelsUsage",
            dependencies: ["ModelsUsageKit"],
            path: "Sources/ModelsUsage"
        ),
        .testTarget(
            name: "ModelsUsageKitTests",
            dependencies: ["ModelsUsageKit"],
            path: "Tests/ModelsUsageKitTests",
            resources: [
                // Pinned sample logs + API responses so the parsers are
                // tested offline, independent of ~/.claude, ~/.codex, or
                // a live KIX server.
                .copy("Fixtures"),
            ]
        ),
    ]
)

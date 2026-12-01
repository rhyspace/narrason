// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "NarrasonTerminalCore",
    platforms: [
        .iOS(.v18),
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "NarrasonTerminalCore",
            targets: ["NarrasonTerminalCore"]
        ),
    ],
    dependencies: [.package(path: "../NarrasonLibraryCore")],
    targets: [
        .testTarget(name: "NarrasonTerminalCoreTests", dependencies: ["NarrasonTerminalCore"]),
        .target(
            name: "NarrasonTerminalCore",
            dependencies: ["NarrasonLibraryCore"],
            path: "Sources/NarrasonTerminalCore"
        ),
    ]
)

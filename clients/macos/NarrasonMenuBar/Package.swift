// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "NarrasonMenuBar",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "NarrasonMenuBar", targets: ["NarrasonMenuBar"]),
    ],
    dependencies: [
        .package(path: "../../apple/NarrasonTerminalCore"),
    ],
    targets: [
        .executableTarget(
            name: "NarrasonMenuBar",
            dependencies: ["NarrasonTerminalCore"],
            path: "Sources/NarrasonMenuBar"
        ),
        .testTarget(
            name: "NarrasonMenuBarTests",
            dependencies: ["NarrasonMenuBar"],
            path: "Tests/NarrasonMenuBarTests"
        ),
    ]
)

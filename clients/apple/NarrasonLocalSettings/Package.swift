// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NarrasonLocalSettings",
    platforms: [.macOS(.v14), .iOS(.v18)],
    products: [.library(name: "NarrasonLocalSettings", targets: ["NarrasonLocalSettings"])],
    dependencies: [.package(path: "../NarrasonTerminalCore"), .package(path: "../NarrasonLibraryCore")],
    targets: [
        .target(name: "NarrasonLocalSettings", dependencies: ["NarrasonTerminalCore", "NarrasonLibraryCore"]),
        .testTarget(name: "NarrasonLocalSettingsTests", dependencies: ["NarrasonLocalSettings"]),
    ]
)

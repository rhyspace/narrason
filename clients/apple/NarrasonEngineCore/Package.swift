// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NarrasonEngineCore",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "NarrasonEngineCore", targets: ["NarrasonEngineCore"])],
    dependencies: [.package(path: "../NarrasonTerminalCore"), .package(path: "../NarrasonLocalSettings")],
    targets: [
        .target(name: "NarrasonEngineCore", dependencies: ["NarrasonTerminalCore", "NarrasonLocalSettings"]),
        .testTarget(name: "NarrasonEngineCoreTests", dependencies: ["NarrasonEngineCore"]),
    ]
)

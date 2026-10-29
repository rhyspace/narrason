// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NarrasonEngineCore",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "NarrasonEngineCore", targets: ["NarrasonEngineCore"])],
    targets: [
        .target(name: "NarrasonEngineCore"),
        .testTarget(name: "NarrasonEngineCoreTests", dependencies: ["NarrasonEngineCore"]),
    ]
)

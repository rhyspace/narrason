// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NarrasonLibraryCore", platforms: [.macOS(.v14), .iOS(.v18)],
    products: [.library(name: "NarrasonLibraryCore", targets: ["NarrasonLibraryCore"])],
    targets: [.target(name: "NarrasonLibraryCore"),
              .testTarget(name: "NarrasonLibraryCoreTests", dependencies: ["NarrasonLibraryCore"])])

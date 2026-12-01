// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "NarrasonAudit", platforms: [.macOS(.v14)], dependencies: [
.package(path: "../../../clients/apple/NarrasonEngineCore"),
.package(path: "../../../clients/apple/NarrasonLocalSettings"),
.package(path: "../../../clients/apple/NarrasonTerminalCore")],
targets: [.testTarget(name: "AuditTests", dependencies: [.product(name: "NarrasonEngineCore", package: "NarrasonEngineCore"), .product(name: "NarrasonLocalSettings", package: "NarrasonLocalSettings"), .product(name: "NarrasonTerminalCore", package: "NarrasonTerminalCore")])])

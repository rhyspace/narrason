import Foundation
import XCTest
@testable import NarrasonMenuBar

final class ServiceLifecycleTests: XCTestCase {
    final class FakeLaunchd: @unchecked Sendable {
        var running = false
        var failStop = false
        var calls: [[String]] = []
        func run(_ args: [String]) throws -> String {
            calls.append(args)
            switch args[0] {
            case "print":
                if !running { throw NSError(domain: "missing", code: 1) }
                return "state = running"
            case "bootstrap": running = true
            case "bootout":
                if failStop { throw NSError(domain: "stop-failed", code: 1) }
                running = false
            default: break
            }
            return ""
        }
    }

    func fixture(_ directory: URL, _ fake: FakeLaunchd) throws -> NarrasonLaunchAgent {
        let payload = directory.appending(path: "Payload")
        for path in ["bin/node", "dist/node/index.js", "dist/client/index.html", ".narrason-server-installation"] {
            let target = payload.appending(path: path)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("fixture".utf8).write(to: target)
        }
        return NarrasonLaunchAgent(installationURL: directory.appending(path: "LaunchAgents/service.plist"),
                                   managedRoot: directory.appending(path: "Server"), payloadRoot: payload,
                                   buildRoot: directory, nodeURL: URL(fileURLWithPath: "/usr/bin/true"),
                                   commandRunner: { try fake.run($0) })
    }

    func testIndependentInstallStartStopAndCleanUninstall() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fake = FakeLaunchd()
        let agent = try fixture(directory, fake)
        let client = directory.appending(path: "ClientSettings")
        try Data("client".utf8).write(to: client)
        XCTAssertFalse(agent.isInstalled)
        XCTAssertThrowsError(try agent.start())
        try agent.install()
        XCTAssertTrue(agent.isInstalled)
        XCTAssertFalse(agent.isRunning)
        XCTAssertTrue(agent.hasManagedFiles)
        let registration = try plist(agent)
        XCTAssertEqual(registration["WorkingDirectory"] as? String, agent.serverDirectory.path)
        XCTAssertEqual((registration["ProgramArguments"] as? [String])?.first, agent.serverDirectory.appending(path: "bin/node").path)
        XCTAssertEqual((registration["EnvironmentVariables"] as? [String: String])?["NARRASON_HOST"], "127.0.0.1")
        XCTAssertEqual((registration["EnvironmentVariables"] as? [String: String])?["NARRASON_HOME"], agent.stateDirectory.path)
        XCTAssertEqual(registration["StandardErrorPath"] as? String, agent.stateDirectory.appending(path: "logs/stderr.log").path)
        try agent.start()
        XCTAssertTrue(agent.isRunning)
        try agent.stop()
        XCTAssertFalse(agent.isRunning)
        XCTAssertTrue(agent.isInstalled)
        XCTAssertEqual(try plist(agent)["RunAtLoad"] as? Bool, false)
        XCTAssertEqual(try plist(agent)["KeepAlive"] as? Bool, false)
        for file in [".env", "recording.wav", "logs/stderr.log"] {
            try Data("private server data".utf8).write(to: agent.stateDirectory.appending(path: file))
        }
        try agent.start()
        try agent.uninstall()
        XCTAssertFalse(agent.isInstalled)
        XCTAssertFalse(agent.isRunning)
        XCTAssertFalse(FileManager.default.fileExists(atPath: agent.serverDirectory.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: agent.stateDirectory.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: agent.plistURL.path))
        XCTAssertEqual(try String(contentsOf: client, encoding: .utf8), "client")
        // Installer media remains separate; a reinstall has no old runtime data.
        try agent.install()
        XCTAssertFalse(FileManager.default.fileExists(atPath: agent.stateDirectory.appending(path: ".env").path))
    }

    func testLegacyRunningServiceIsInstalledAndStopRemainsRestartable() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fake = FakeLaunchd()
        let agent = try fixture(directory, fake)
        fake.running = true
        XCTAssertTrue(agent.isInstalled)
        XCTAssertTrue(agent.isLegacyInstallation)
        try agent.install()
        XCTAssertFalse(fake.calls.contains { ["bootout", "bootstrap"].contains($0[0]) })
        try agent.stop()
        XCTAssertTrue(agent.isInstalled)
        XCTAssertFalse(agent.isRunning)
        try agent.start()
        XCTAssertTrue(agent.isRunning)
        try agent.uninstall()
        XCTAssertFalse(agent.isInstalled)
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appending(path: "Payload").path))
    }

    func testFailedStopDoesNotDeleteServerFiles() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fake = FakeLaunchd()
        let agent = try fixture(directory, fake)
        try agent.install()
        try agent.start()
        fake.failStop = true
        XCTAssertThrowsError(try agent.uninstall())
        XCTAssertTrue(agent.hasManagedFiles)
        XCTAssertTrue(FileManager.default.fileExists(atPath: agent.plistURL.path))
    }

    func testUninstallRefusesLinkedInstallationAndKeepsUserData() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fake = FakeLaunchd()
        let agent = try fixture(directory, fake)
        try agent.install()
        let owned = directory.appending(path: "Owned")
        try FileManager.default.moveItem(at: agent.stateDirectory, to: owned)
        try FileManager.default.createSymbolicLink(at: agent.stateDirectory, withDestinationURL: owned)
        XCTAssertThrowsError(try agent.uninstall())
        XCTAssertTrue(FileManager.default.fileExists(atPath: owned.appending(path: "server/.narrason-server-installation").path))
    }

    private func plist(_ agent: NarrasonLaunchAgent) throws -> [String: Any] {
        try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: agent.plistURL), format: nil) as? [String: Any])
    }
}

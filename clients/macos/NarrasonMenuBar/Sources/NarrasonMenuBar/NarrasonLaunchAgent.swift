import Foundation

enum NarrasonLaunchAgentError: LocalizedError {
    case serviceBuildUnavailable
    case nodeUnavailable
    case launchctlFailed(String)

    var errorDescription: String? {
        switch self {
        case .serviceBuildUnavailable:
            "找不到独立服务安装包。请将 Narrason.app 与 NarrasonServer 放在同一文件夹后安装服务端。"
        case .nodeUnavailable:
            "找不到用于启动 Narrason 的 Node.js。"
        case .launchctlFailed(let message):
            message
        }
    }
}

struct NarrasonLaunchAgent: @unchecked Sendable {
    static let label = "com.openai.rarrason.prototype"

    private let fileManager = FileManager.default
    var installationURL: URL?
    var managedRoot: URL?
    var payloadRoot: URL?
    var buildRoot: URL?
    var nodeURL: URL?
    var commandRunner: (@Sendable ([String]) throws -> String)?


    var plistURL: URL {
        installationURL ?? fileManager.homeDirectoryForCurrentUser
            .appending(path: "Library/LaunchAgents/\(Self.label).plist")
    }

    var stateDirectory: URL {
        managedRoot ?? fileManager.homeDirectoryForCurrentUser
            .appending(path: ".narrason", directoryHint: .isDirectory)
    }

    var serverDirectory: URL { stateDirectory.appending(path: "server", directoryHint: .isDirectory) }

    var hasManagedFiles: Bool {
        fileManager.fileExists(atPath: serverDirectory.appending(path: ".narrason-server-installation").path)
    }

    // A loaded legacy service is installed even when it has no persistent plist.
    var isInstalled: Bool {
        hasManagedFiles || fileManager.fileExists(atPath: plistURL.path) || isLoaded
    }

    var isLegacyInstallation: Bool { isInstalled && !hasManagedFiles }

    var isRunning: Bool {
        guard let output = try? launchctl(["print", domainTarget]) else { return false }
        return output.contains("state = running")
    }
    private var isLoaded: Bool { (try? launchctl(["print", domainTarget])) != nil }

    func install() throws {
        guard !isInstalled else { return }
        let payload = try payloadURL()
        for path in ["bin/node", "dist/node/index.js", "dist/client/index.html", ".narrason-server-installation"] {
            guard fileManager.fileExists(atPath: payload.appending(path: path).path) else {
                throw NarrasonLaunchAgentError.serviceBuildUnavailable
            }
        }
        guard !fileManager.fileExists(atPath: stateDirectory.path) else {
            throw NarrasonLaunchAgentError.launchctlFailed("服务端目录包含未识别文件，未覆盖。")
        }
        try fileManager.createDirectory(at: stateDirectory, withIntermediateDirectories: true)
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stateDirectory.path)
        do {
            try fileManager.copyItem(at: payload, to: serverDirectory)
            try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: serverDirectory.path)
            try fileManager.createDirectory(at: stateDirectory.appending(path: "logs"), withIntermediateDirectories: true)
            try writeRegistration(enabled: false)
        } catch {
            // Only roll back files created by this installation attempt.
            try? fileManager.removeItem(at: stateDirectory)
            throw error
        }
    }

    func start() throws {
        guard !isRunning else { return }
        guard isInstalled else {
            throw NarrasonLaunchAgentError.launchctlFailed("请先安装服务端。")
        }
        if isLoaded { try launchctl(["bootout", domainTarget]) }
        if hasManagedFiles {
            try writeRegistration(enabled: true)
            try launchctl(["bootstrap", domain, plistURL.path])
        } else if fileManager.fileExists(atPath: plistURL.path) {
            var plist = try readRegistration()
            plist["RunAtLoad"] = true
            plist["KeepAlive"] = true
            try saveRegistration(plist)
            try launchctl(["bootstrap", domain, plistURL.path])
        } else {
            throw NarrasonLaunchAgentError.launchctlFailed("旧版服务缺少启动文件，请卸载后重新安装独立服务端。")
        }
    }

    func stop() throws {
        // Capture legacy submit metadata before bootout so stopping keeps it installed.
        if isLoaded && !fileManager.fileExists(atPath: plistURL.path) && !hasManagedFiles {
            let root = try serviceRootURL()
            let node = try nodeExecutableURL()
            try saveRegistration([
                "Label": Self.label,
                "ProgramArguments": [node.path, root.appending(path: "dist/node/index.js").path],
                "WorkingDirectory": root.path,
                "RunAtLoad": false, "KeepAlive": false,
                "EnvironmentVariables": ["NARRASON_HOST": "127.0.0.1", "NARRASON_PORT": "17831"],
            ])
        }
        if isLoaded { try launchctl(["bootout", domainTarget]) }
        if fileManager.fileExists(atPath: plistURL.path) {
            var plist = try readRegistration()
            plist["RunAtLoad"] = false
            plist["KeepAlive"] = false
            try saveRegistration(plist)
        }
    }

    func uninstall() throws {
        // Unload first; never delete live server files if stopping fails.
        if isLoaded { try launchctl(["bootout", domainTarget]) }
        if hasManagedFiles {
            let values = try stateDirectory.resourceValues(forKeys: [.isSymbolicLinkKey])
            let runtimeValues = try serverDirectory.resourceValues(forKeys: [.isSymbolicLinkKey])
            guard values.isSymbolicLink != true, runtimeValues.isSymbolicLink != true else {
                throw NarrasonLaunchAgentError.launchctlFailed("服务端目录是符号链接，未删除。")
            }
            try fileManager.removeItem(at: stateDirectory)
        }
        if fileManager.fileExists(atPath: plistURL.path) { try fileManager.removeItem(at: plistURL) }
    }

    func restart() throws {
        try start()
        try launchctl(["kickstart", "-k", domainTarget])
    }

    private var domain: String { "gui/\(getuid())" }
    private var domainTarget: String { "\(domain)/\(Self.label)" }

    private func payloadURL() throws -> URL {
        if let payloadRoot { return payloadRoot }
        let name = Bundle.main.object(forInfoDictionaryKey: "NarrasonServerPayloadName") as? String ?? "NarrasonServer"
        guard !name.isEmpty, !name.contains("/"), name != ".", name != ".." else {
            throw NarrasonLaunchAgentError.serviceBuildUnavailable
        }
        return Bundle.main.bundleURL.deletingLastPathComponent().appending(path: name, directoryHint: .isDirectory)
    }

    private func writeRegistration(enabled: Bool) throws {
        try saveRegistration([
            "Label": Self.label,
            "ProgramArguments": [serverDirectory.appending(path: "bin/node").path,
                                 serverDirectory.appending(path: "dist/node/index.js").path],
            "WorkingDirectory": serverDirectory.path,
            "RunAtLoad": enabled, "KeepAlive": enabled,
            "StandardOutPath": stateDirectory.appending(path: "logs/stdout.log").path,
            "StandardErrorPath": stateDirectory.appending(path: "logs/stderr.log").path,
            "EnvironmentVariables": ["NARRASON_HOST": "127.0.0.1", "NARRASON_PORT": "17831", "NARRASON_HOME": stateDirectory.path],
        ])
    }

    private func readRegistration() throws -> [String: Any] {
        guard let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: plistURL), format: nil) as? [String: Any] else {
            throw NarrasonLaunchAgentError.launchctlFailed("无法读取服务端启动文件。")
        }
        return plist
    }

    private func saveRegistration(_ plist: [String: Any]) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try fileManager.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: plistURL, options: .atomic)
    }

    private func serviceRootURL() throws -> URL {
        if let buildRoot { return buildRoot }
        // Preserve a running legacy registration from launchd, without baking
        // the development machine's source directory into the App bundle.
        let output = try launchctl(["print", domainTarget])
        guard let line = output.split(separator: "\n").first(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("working directory = ") }) else {
            throw NarrasonLaunchAgentError.serviceBuildUnavailable
        }
        let path = line.trimmingCharacters(in: .whitespaces).dropFirst("working directory = ".count)
        let root = URL(fileURLWithPath: String(path))
        guard fileManager.fileExists(atPath: root.appending(path: "dist/node/index.js").path) else {
            throw NarrasonLaunchAgentError.serviceBuildUnavailable
        }
        return root
    }

    private func nodeExecutableURL() throws -> URL {
        if let nodeURL { return nodeURL }
        let candidates = [
            fileManager.homeDirectoryForCurrentUser.appending(path: ".local/bin/node"),
            URL(fileURLWithPath: "/opt/homebrew/bin/node"),
            URL(fileURLWithPath: "/usr/local/bin/node"),
        ]
        guard let node = candidates.first(where: { fileManager.isExecutableFile(atPath: $0.path) }) else {
            throw NarrasonLaunchAgentError.nodeUnavailable
        }
        return node
    }

    @discardableResult
    private func launchctl(_ arguments: [String]) throws -> String {
        if let commandRunner { return try commandRunner(arguments) }
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let captured = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(data: captured, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw NarrasonLaunchAgentError.launchctlFailed(message?.isEmpty == false ? message! : "无法更新 Narrason 开机启动设置。")
        }
        return String(data: captured, encoding: .utf8) ?? ""
    }

    private func shellQuoted(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "'\\\"'\\\"'"))'"
    }
}

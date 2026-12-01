import Foundation
import Security

/// Successful authorization is reused only in this process; nothing is written
/// to defaults, shared configuration or the app bundle.
private final class AuthorizedCredentialCache: @unchecked Sendable {
    static let shared = AuthorizedCredentialCache()
    private let lock = NSLock()
    private var values: [String:String] = [:]
    func read(_ account: String, load: () throws -> String?) rethrows -> String? {
        try lock.withLock {
            if let value = values[account] { return value }
            let value = try load()
            if let value { values[account] = value }
            return value
        }
    }
    func invalidate(_ account: String) { lock.withLock { _ = values.removeValue(forKey: account) } }
}

/// App-owned Keychain namespace. No keys in defaults, config JSON, logs or exports.
struct LocalCredentialStore: Sendable {
    enum Profile: String, CaseIterable { case payAsYouGo, tokenPlan }
    private let service = "com.narrason.macos.local.alibaba"

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service, kSecAttrAccount as String: account]
    }
    func contains(_ profile: Profile) throws -> Bool {
        // Presence is metadata, not permission to decrypt. Do not fetch the secret
        // merely to draw Settings; a new ad-hoc build can require renewed trust.
        var fields = query(profile.rawValue)
        fields[kSecMatchLimit as String] = kSecMatchLimitOne
        fields[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
        let status = SecItemCopyMatching(fields as CFDictionary, nil)
        if status == errSecItemNotFound { return false }
        guard status == errSecSuccess else { throw failure(status) }
        return true
    }
    func save(_ value: String, profile: Profile) throws { try save(value, account: profile.rawValue) }
    func read(_ profile: Profile, interactive: Bool = false) throws -> String? { try read(account: profile.rawValue, interactive: interactive) }

    private func read(account: String, interactive: Bool = false) throws -> String? {
        try AuthorizedCredentialCache.shared.read(account) {
            try readKeychain(account: account, interactive: interactive)
        }
    }
    private func readKeychain(account: String, interactive: Bool) throws -> String? {
        var fields = query(account)
        fields[kSecReturnData as String] = true
        fields[kSecMatchLimit as String] = kSecMatchLimitOne
        if !interactive { fields[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail }
        var result: CFTypeRef?
        let status = SecItemCopyMatching(fields as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else { throw failure(status) }
        return value
    }
    private func save(_ value: String, account: String) throws {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NSError(domain: "NarrasonLocalCredentials", code: 1, userInfo: [NSLocalizedDescriptionKey: "API Key 不能为空。"])
        }
        AuthorizedCredentialCache.shared.invalidate(account)
        let data = Data(value.utf8)
        let status = SecItemUpdate(query(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var fields = query(account)
            fields[kSecValueData as String] = data
            fields[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            fields[kSecAttrLabel as String] = "Narrason · Alibaba · " + account
            let added = SecItemAdd(fields as CFDictionary, nil)
            guard added == errSecSuccess else { throw failure(added) }
        } else if status != errSecSuccess { throw failure(status) }
        guard try read(account: account) == value else { throw failure(errSecDecode) }
    }
    private func failure(_ status: OSStatus) -> Error {
        NSError(domain: "NarrasonLocalKeychain", code: Int(status),
            userInfo: [NSLocalizedDescriptionKey: "安全存储暂不可用（\(status)）。"])
    }

    /// A unique dummy item only; never mutates either real credential profile.
    func selfTest() throws {
        let account = "self-test-" + UUID().uuidString
        defer { SecItemDelete(query(account) as CFDictionary); AuthorizedCredentialCache.shared.invalidate(account) }
        try save("dummy-local-keychain-test", account: account)
        guard try read(account: account) == "dummy-local-keychain-test" else { throw failure(errSecDecode) }
    }
}

enum LocalCredentialCommand {
    /// One-time migration via stdin. The normal app never reads the old runtime.
    /// Returns only success/presence, never the supplied values.
    static func runIfRequested() -> Int32? {
        let args = CommandLine.arguments
        guard args.contains("--credential-self-test") || args.contains("--import-credentials-stdin") else { return nil }
        do {
            let store = LocalCredentialStore()
            if args.contains("--credential-self-test") {
                try store.selfTest()
                print("Keychain dummy save/read/delete: OK")
            } else {
                let data = FileHandle.standardInput.readDataToEndOfFile()
                let values = try JSONDecoder().decode([String: String].self, from: data)
                for profile in LocalCredentialStore.Profile.allCases {
                    if try store.contains(profile) { print("\(profile.rawValue): existing item preserved"); continue }
                    guard let value = values[profile.rawValue], !value.isEmpty else { print("\(profile.rawValue): source absent"); continue }
                    try store.save(value, profile: profile)
                    print("\(profile.rawValue): imported and read-back verified")
                }
            }
            return 0
        } catch {
            // Do not propagate decoding errors or user-supplied text into logs.
            print("Credential operation failed (\((error as NSError).code)); no key values logged")
            return 1
        }
    }
}

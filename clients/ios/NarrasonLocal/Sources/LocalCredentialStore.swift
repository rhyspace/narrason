import Foundation
import Security
import LocalAuthentication

/// App-owned Keychain namespace. No keys in defaults, config JSON, logs or exports.
struct LocalCredentialStore: Sendable {
    enum Profile: String, CaseIterable { case payAsYouGo, tokenPlan }
    private let service = "com.narrason.ios.local.alibaba"

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service, kSecAttrAccount as String: account]
    }
    func contains(_ profile: Profile) throws -> Bool {
        // Presence is metadata, not permission to decrypt. Do not fetch the secret
        // merely to draw Settings; a new ad-hoc build can require renewed trust.
        var fields = query(profile.rawValue)
        fields[kSecMatchLimit as String] = kSecMatchLimitOne
        let context = LAContext(); context.interactionNotAllowed = true
        fields[kSecUseAuthenticationContext as String] = context
        let status = SecItemCopyMatching(fields as CFDictionary, nil)
        if status == errSecItemNotFound { return false }
        guard status == errSecSuccess else { throw failure(status) }
        return true
    }
    func save(_ value: String, profile: Profile) throws { try save(value, account: profile.rawValue) }
    func read(_ profile: Profile, interactive: Bool = false) throws -> String? { try read(account: profile.rawValue, interactive: interactive) }

    private func read(account: String, interactive: Bool = false) throws -> String? {
        var fields = query(account)
        fields[kSecReturnData as String] = true
        fields[kSecMatchLimit as String] = kSecMatchLimitOne
        if !interactive { let context = LAContext(); context.interactionNotAllowed = true; fields[kSecUseAuthenticationContext as String] = context }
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
        let data = Data(value.utf8)
        let status = SecItemUpdate(query(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var fields = query(account)
            fields[kSecValueData as String] = data
            fields[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            fields[kSecAttrLabel as String] = "Narrason Local · Alibaba · " + account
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
        defer { SecItemDelete(query(account) as CFDictionary) }
        try save("dummy-local-keychain-test", account: account)
        guard try read(account: account) == "dummy-local-keychain-test" else { throw failure(errSecDecode) }
    }
}

import Foundation
protocol SummaryCredentialStoring: Sendable {
    func read() throws -> String?
    func save(_ key: String) throws
    func remove() throws
}
#if os(macOS)
import Security

/// Non-synchronizing Keychain item; only the collector reads the secret.
struct SummaryCredential: SummaryCredentialStoring {
    let namespace: String
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.sethkvam.Later.OpenAI",
         kSecAttrAccount as String: namespace, kSecAttrSynchronizable as String: false,
         kSecUseDataProtectionKeychain as String: false]
    }
    func read() throws -> String? {
        var query = query
        query[kSecReturnData as String] = true
        query[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data, let value = String(data: data, encoding: .utf8) else { throw SummaryError.credential }
        return value
    }
    func save(_ key: String) throws {
        guard !key.isEmpty, key.utf8.count <= 1024, !key.contains(where: \.isWhitespace) else { throw SummaryError.credential }
        let data = Data(key.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var new = query; new[kSecValueData as String] = data
            // The Mac helper also supports ad-hoc local builds. Use the local,
            // file-based Keychain; data-protection accessibility classes require
            // signing entitlements and do not apply to this Keychain.
            guard SecItemAdd(new as CFDictionary, nil) == errSecSuccess else { throw SummaryError.credential }
        } else if status != errSecSuccess { throw SummaryError.credential }
    }
    func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw SummaryError.credential }
    }
}
#endif

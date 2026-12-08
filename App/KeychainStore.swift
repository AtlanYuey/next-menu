import Foundation
import Security

/// API keys live only here, never in files, iCloud key-value storage or exports.
/// With sync on they travel through iCloud Keychain, end-to-end encrypted.
enum KeychainStore {
    private static let service = "com.atlanyuey.nextmenu.keys"

    static func key(for id: UUID) -> String? {
        var query = base(id)
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func hasKey(for id: UUID) -> Bool {
        !(key(for: id) ?? "").isEmpty
    }

    @discardableResult
    static func setKey(_ key: String, for id: UUID, synchronizable: Bool) -> Bool {
        delete(id)
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return true }
        var item = base(id)
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrSynchronizable as String] = synchronizable
        item[kSecAttrAccessible as String] = synchronizable ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        item[kSecAttrLabel as String] = "下一顿 API Key"
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ id: UUID) {
        var query = base(id)
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        SecItemDelete(query as CFDictionary)
    }

    /// Moves existing keys into or out of iCloud Keychain.
    static func setSynchronizable(_ synchronizable: Bool, ids: [UUID]) {
        for id in ids {
            if let key = key(for: id) { setKey(key, for: id, synchronizable: synchronizable) }
        }
    }

    private static func base(_ id: UUID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
        ]
    }
}

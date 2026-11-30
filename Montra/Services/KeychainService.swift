import Foundation
import Security

protocol SecureStoring {
    func set(_ data: Data, for key: String) throws
    func data(for key: String) -> Data?
    func remove(_ key: String)
}

extension SecureStoring {
    func setBool(_ value: Bool, for key: String) throws { try set(Data([value ? 1 : 0]), for: key) }
    func bool(for key: String) -> Bool { data(for: key)?.first == 1 }
}

struct KeychainError: LocalizedError {
    let status: OSStatus
    var errorDescription: String? { "Keychain error (\(status))" }
}

/// Keychain-backed storage. Items are device-only and available only while unlocked.
struct KeychainService: SecureStoring {
    var service = "com.montra.app"

    private func baseQuery(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: key]
    }

    func set(_ data: Data, for key: String) throws {
        var query = baseQuery(key)
        SecItemDelete(query as CFDictionary)
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func data(for key: String) -> Data? {
        var query = baseQuery(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    func remove(_ key: String) {
        SecItemDelete(baseQuery(key) as CFDictionary)
    }
}

/// In-memory implementation for tests/previews.
final class InMemorySecureStore: SecureStoring {
    private var items: [String: Data] = [:]
    func set(_ data: Data, for key: String) throws { items[key] = data }
    func data(for key: String) -> Data? { items[key] }
    func remove(_ key: String) { items[key] = nil }
}

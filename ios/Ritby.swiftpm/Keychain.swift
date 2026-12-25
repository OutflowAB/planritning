import Foundation
import Security

/// The phone's login and its own id. They stay on this phone, also when a backup moves to another.
nonisolated struct Keychain {
    /// Another name keeps a test away from what is real.
    var service = "se.outflow.ritby"

    func load<Value: Decodable>(_ type: Value.Type, _ key: String) -> Value? {
        var question = item(key)
        question[kSecReturnData] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(question as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// False when it could not be kept. Nil takes it away.
    @discardableResult
    func save<Value: Encodable>(_ value: Value?, _ key: String) -> Bool {
        SecItemDelete(item(key) as CFDictionary)
        guard let value else { return true }
        guard let data = try? JSONEncoder().encode(value) else { return false }
        var new = item(key)
        new[kSecValueData] = data
        // Readable for a send in the background, but not before the phone has been unlocked once.
        new[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }

    private func item(_ key: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: key]
    }
}

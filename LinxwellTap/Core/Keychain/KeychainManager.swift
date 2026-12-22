import Foundation
import Security

/// Keychain wrapper — replaces expo-secure-store.
///
/// Stores tokens in the iOS Keychain with kSecAttrAccessibleAfterFirstUnlock
/// so they survive app restarts but are protected when device is locked.
enum KeychainManager {

    // MARK: - Keys

    static let guestTokenKey = "tap_guest_token"
    static let guestOnboardedKey = "tap_guest_onboarded"
    static let pushTokenKey = "tap_push_token"
    static let scannerDeviceTokenKey = "tap_scanner_device_token"
    static let scannerDeviceUserKey = "tap_scanner_device_user"

    // MARK: - Read

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: bundleIdentifier,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }

        return String(data: data, encoding: .utf8)
    }

    // MARK: - Write

    @discardableResult
    static func set(_ key: String, value: String) -> Bool {
        // Delete existing item first (upsert pattern)
        delete(key)

        guard let data = value.data(using: .utf8) else { return false }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: bundleIdentifier,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        return status == errSecSuccess
    }

    // MARK: - Delete

    @discardableResult
    static func delete(_ key: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: bundleIdentifier,
        ]

        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    // MARK: - Helpers

    private static var bundleIdentifier: String {
        Bundle.main.bundleIdentifier ?? "com.linxwell.tap"
    }
}

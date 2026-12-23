import Foundation
import Security

/// The PINs, one for each frame. They stay on this device: not in backups for another one, not in iCloud.
enum Keychain {
    private static let service = "Frame PIN"

    static func pin(for frame: UUID) -> String? {
        var query = item(frame)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func save(_ pin: String, for frame: UUID) -> Bool {
        remove(for: frame)
        var new = item(frame)
        new[kSecValueData as String] = Data(pin.utf8)
        new[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }

    static func remove(for frame: UUID) {
        SecItemDelete(item(frame) as CFDictionary)
    }

    /// The Keychain outlives the app: what an earlier installation left goes when the app starts for the first time.
    static func removeAll() {
        SecItemDelete(all as CFDictionary)
    }

    private static func item(_ frame: UUID) -> [String: Any] {
        var item = all
        item[kSecAttrAccount as String] = frame.uuidString
        return item
    }

    /// An app group is a Keychain group, too, but never the one that iOS takes by itself: without its name the PIN would lie where the
    /// share sheet cannot read it.
    private static var all: [String: Any] {
        var all: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        if let group = Places.group { all[kSecAttrAccessGroup as String] = group }
        return all
    }
}

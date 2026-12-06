import Foundation
import Security

/// The ring's pairing key, kept in iCloud Keychain so it follows the person to a new or
/// second iPhone. It is the only copy: the ring stores the key but never reads it back.
///
/// iCloud Keychain is end-to-end encrypted, which is why the key lives here and not in
/// CloudKit. With iCloud Keychain switched off the item simply stays on this device.
enum RingKeychain {
    struct Entry: Equatable {
        var keyHex: String
        /// The ring the key belongs to, once a pairing or sync has learned it.
        var serial: String?
    }

    private static var query: [String: Any] { [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.jonathanng.sleepywear.ring-key",
        kSecAttrAccount as String: "primary",
        kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
    ] }

    static func load() -> Entry? {
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecReturnAttributes as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(lookup as CFDictionary, &item) == errSecSuccess,
              let found = item as? [String: Any],
              let data = found[kSecValueData as String] as? Data,
              let keyHex = String(data: data, encoding: .utf8) else { return nil }
        let entry = Entry(keyHex: keyHex, serial: found[kSecAttrComment as String] as? String)
        // A key saved before iCloud sync existed is device-only; move it over.
        if found[kSecAttrSynchronizable as String] as? Bool != true { save(entry) }
        return entry
    }

    @discardableResult
    static func save(_ entry: Entry) -> Bool {
        var synced = query
        synced[kSecAttrSynchronizable as String] = true
        var values: [String: Any] = [kSecValueData as String: Data(entry.keyHex.utf8)]
        if let serial = entry.serial { values[kSecAttrComment as String] = serial }
        if SecItemUpdate(synced as CFDictionary, values as CFDictionary) == errSecSuccess { return true }

        // Synchronised items can't use a this-device-only protection class.
        values[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        guard SecItemAdd(synced.merging(values) { $1 } as CFDictionary, nil) == errSecSuccess else { return false }
        // Only once the synced copy exists is an older device-only copy removed, so a failed save never loses the key.
        var local = query
        local[kSecAttrSynchronizable as String] = false
        SecItemDelete(local as CFDictionary)
        return true
    }

    /// Removes the key from this iPhone and, through iCloud Keychain, from the person's other devices.
    static func delete() {
        SecItemDelete(query as CFDictionary)
    }
}

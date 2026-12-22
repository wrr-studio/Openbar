// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import Foundation
import Security

/// A secret kept in the login keychain, never in the app's preferences. The
/// item is named after the app's bundle id, so a test copy under another id
/// neither reads nor replaces the real app's.
enum KeychainSecret {
    static func service(_ name: String) -> String {
        (Bundle.main.bundleIdentifier ?? "com.openbar.app") + "." + name
    }

    private static func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service(name),
         kSecAttrAccount as String: name]
    }

    static func read(_ name: String) -> String? {
        guard case .found(let secret) = look(name) else { return nil }
        return secret
    }

    /// What reading an item came to. Locked, or refused by the person, is not
    /// missing: the secret is still there (#602).
    enum Answer: Equatable {
        case found(String)
        case missing
        case locked
    }

    /// Reads an item. With `asking` off the keychain brings up no window of
    /// its own, to unlock it or to let this app in: the item is locked then.
    static func look(_ name: String, asking: Bool = true) -> Answer {
        var query = query(name)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = gate.withLock {
            // The login keychain takes this for the whole app at once, so
            // nothing else reads meanwhile.
            if !asking { SecKeychainSetUserInteractionAllowed(false) }
            defer { if !asking { SecKeychainSetUserInteractionAllowed(true) } }
            return SecItemCopyMatching(query as CFDictionary, &item)
        }
        return answer(status, item as? Data)
    }

    static func answer(_ status: OSStatus, _ data: Data?) -> Answer {
        switch status {
        case errSecSuccess: return data.flatMap { String(data: $0, encoding: .utf8) }.map { .found($0) } ?? .missing
        case errSecItemNotFound: return .missing
        default: return .locked
        }
    }

    private static let gate = NSLock()

    @discardableResult
    static func write(_ value: String, _ name: String, label: String) -> Bool {
        let data = Data(value.utf8)
        let update: [String: Any] = [kSecValueData as String: data, kSecAttrLabel as String: label]
        return gate.withLock {
            let status = SecItemUpdate(query(name) as CFDictionary, update as CFDictionary)
            if status == errSecSuccess { return true }
            guard status == errSecItemNotFound else { return false }
            var add = query(name)
            add[kSecValueData as String] = data
            add[kSecAttrLabel as String] = label
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
    }

    @discardableResult
    static func delete(_ name: String) -> Bool {
        let status = gate.withLock { SecItemDelete(query(name) as CFDictionary) }
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

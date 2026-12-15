import Foundation
import Security

/// Stores VPN credentials as generic-password items (service `com.burrow.vpn`,
/// account = config name). The secret payload is a small JSON blob.
enum Keychain {
    /// New service name: items created before 1.0.1 were tied to one specific build of the app and made macOS
    /// ask for permission again after every rebuild. Items below are created without a per-app allow-list.
    static let service = "com.burrow.login"

    struct Credentials: Codable, Equatable {
        var username: String
        var password: String
    }

    private static func baseQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    @discardableResult
    static func save(_ creds: Credentials, account: String) -> Bool {
        guard let data = try? JSONEncoder().encode(creds) else { return false }
        let update = SecItemUpdate(baseQuery(account) as CFDictionary,
                                   [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return true }
        var add = baseQuery(account)
        add[kSecValueData as String] = data
        var add2 = add
        add2[kSecReturnRef as String] = true
        var ref: CFTypeRef?
        guard SecItemAdd(add2 as CFDictionary, &ref) == errSecSuccess else { return false }
        if let ref { openAccess(ref as! SecKeychainItem) }
        return true
    }

    /// Removes the per-app allow-list from a new item, so macOS never shows the
    /// "Burrow wants to use your confidential information" prompt. The secret stays encrypted in the login
    /// keychain; the trade-off is that any program running as you can read it without a prompt.
    private static func openAccess(_ item: SecKeychainItem) {
        var accessRef: SecAccess?
        guard SecKeychainItemCopyAccess(item, &accessRef) == errSecSuccess, let access = accessRef,
              let acls = SecAccessCopyMatchingACLList(access, kSecACLAuthorizationDecrypt) as? [SecACL] else { return }
        for acl in acls {
            var apps: CFArray?; var desc: CFString?; var sel = SecKeychainPromptSelector()
            guard SecACLCopyContents(acl, &apps, &desc, &sel) == errSecSuccess else { continue }
            SecACLSetContents(acl, nil, (desc ?? "Burrow VPN login" as CFString), [])   // nil = any app, no prompt
        }
        SecKeychainItemSetAccess(item, access)
    }

    static func load(account: String) -> Credentials? {
        var q = baseQuery(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }

    /// Existence check without reading the secret (so it never triggers a Keychain prompt).
    static func exists(account: String) -> Bool {
        SecItemCopyMatching(baseQuery(account) as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func delete(account: String) -> Bool {
        let s = SecItemDelete(baseQuery(account) as CFDictionary)
        return s == errSecSuccess || s == errSecItemNotFound
    }
}

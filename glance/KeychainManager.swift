//
//  KeychainManager.swift
//  glance
//
//  Thin, password-agnostic wrapper around Keychain Services — save/read/delete/exists by account.
//
//  Ventura/Intel port: every item lives in the file-based login keychain (`kSecUseDataProtectionKeychain: false`). The
//  data-protection keychain, and with it `SecAccessControl` user-presence items, needs the restricted
//  `keychain-access-groups` entitlement, which only a provisioning profile can grant — a locally signed build gets
//  `errSecMissingEntitlement` (-34018) for every such item. Login-keychain items are readable without a prompt only by the
//  app that created them (matched by code signature), and `SecureCredentialManager` gates the session key behind
//  `LAContext.evaluatePolicy(.deviceOwnerAuthentication)` itself instead of relying on an item ACL.
//
//  Every query is pinned to the login keychain by path, not to the user-settable default keychain or search list (see
//  `loginKeychain`). The default ACL doesn't protect an item's *data* from being overwritten by other same-user processes,
//  so `SecureCredentialManager` never trusts a stored session key it can't check against the data it encrypted.
//

import Foundation
import Security
import LocalAuthentication

enum KeychainError: LocalizedError {
    case itemNotFound
    case unexpectedData
    case accessControlFailed(String)
    case authenticationFailed
    case osStatus(OSStatus)

    var errorDescription: String? {
        switch self {
        case .itemNotFound:
            return "Keychain item not found."
        case .unexpectedData:
            return "Keychain item had an unexpected format."
        case .accessControlFailed(let msg):
            return "Couldn't create Keychain access control: \(msg)"
        case .authenticationFailed:
            return "Authentication was cancelled or failed."
        case .osStatus(let status):
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
            return "Keychain error: \(message)"
        }
    }
}

enum KeychainManager {
    nonisolated static let service = "com.jonathan.glance"

    /// Ventura port: every query is pinned to the login keychain *by path*. Without a pin, SecItem follows the user's
    /// default keychain (for adds) and keychain search list (for lookups, updates and deletes), and any process running as
    /// this user can change both without a prompt (`security default-keychain -s …`, `security list-keychains -s …`).
    /// That would let malware receive newly written secrets in a keychain whose password it knows, or put a planted
    /// `sessionKey` ahead of the real one. Upstream's data-protection keychain has no user-editable search list.
    ///
    /// The home directory comes from the user database rather than `NSHomeDirectory()`, which honors
    /// `CFFIXED_USER_HOME` from the launch environment. `nil` (fail closed) if the login keychain can't be opened.
    private static let loginKeychain: SecKeychain? = {
        guard let entry = getpwuid(getuid()), let home = entry.pointee.pw_dir else { return nil }
        let path = String(cString: home) + "/Library/Keychains/login.keychain-db"
        var keychain: SecKeychain?
        guard SecKeychainOpen(path, &keychain) == errSecSuccess, let keychain else { return nil }
        // SecKeychainOpen only builds a reference; this confirms the keychain file really exists.
        var status: SecKeychainStatus = 0
        guard SecKeychainGetStatus(keychain, &status) == errSecSuccess else { return nil }
        return keychain
    }()

    nonisolated private static func pinnedKeychain() throws -> SecKeychain {
        guard let loginKeychain else { throw KeychainError.osStatus(errSecNoSuchKeychain) }
        return loginKeychain
    }

    /// Base query for this account's generic-password item, restricted to the login keychain (see `loginKeychain`).
    nonisolated private static func itemQuery(account: String, in keychain: SecKeychain) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecUseDataProtectionKeychain as String: false,
            kSecMatchSearchList as String: [keychain],
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    /// Attributes-only existence check. Only for items without access control: on a user-presence item (the session key)
    /// even this lookup raises a Touch ID prompt, and a cancelled prompt reports `errSecItemNotFound`.
    nonisolated static func exists(account: String) -> Bool {
        // Ventura port: as with any other lookup error below, an unopenable login keychain counts as "can't rule it out",
        // so callers such as `unlockSession` never take it as permission to mint a fresh key over existing data.
        guard let keychain = try? pinnedKeychain() else { return true }
        var query = itemQuery(account: account, in: keychain)
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        return status != errSecItemNotFound
    }

    /// Pass an `LAContext` to authorize a read on an access-controlled item — the OS presents the prompt during this call.
    nonisolated static func read(account: String, context: LAContext? = nil) throws -> Data {
        var query = itemQuery(account: account, in: try pinnedKeychain())
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        if let context {
            query[kSecUseAuthenticationContext as String] = context
        } else {
            // Reads without a context happen at the lock screen, where no UI can be answered: fail fast (e.g. if the login
            // keychain itself is locked) rather than block on a keychain prompt nobody can see.
            query[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
        }
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else { throw KeychainError.unexpectedData }
            return data
        case errSecItemNotFound:
            throw KeychainError.itemNotFound
        case errSecUserCanceled, errSecAuthFailed, errSecInteractionNotAllowed:
            throw KeychainError.authenticationFailed
        default:
            throw KeychainError.osStatus(status)
        }
    }

    /// Stores `data` as a brand-new item that Glance itself creates in the login keychain.
    ///
    /// Ventura port: upstream updated an existing item in place (`SecItemUpdate`, then add if missing). In the file-based
    /// login keychain any same-user process can add an item under Glance's service/account beforehand, with an ACL that
    /// lets it read the item back. An in-place update would then put Glance's secret into that planted item. Deleting first
    /// and always adding means the stored item carries Glance's own default ACL, which lets only Glance read it (checked on
    /// this Mac: another process can't read or delete such an item without a prompt). If the existing item isn't Glance's to
    /// delete, the delete fails and so does the save, so nothing is written into it.
    ///
    /// The delete/add gap can race with a second save from this process: an `errSecDuplicateItem` means that save added
    /// its item in the gap, so delete and add again rather than surface an avoidable "item already exists" error.
    nonisolated static func save(account: String, data: Data) throws {
        let keychain = try pinnedKeychain()
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecUseDataProtectionKeychain as String: false,
            kSecUseKeychain as String: keychain,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data
        ]

        var status = errSecDuplicateItem
        for _ in 0..<3 {
            try delete(account: account)
            status = SecItemAdd(addQuery as CFDictionary, nil)
            if status == errSecSuccess { return }
            guard status == errSecDuplicateItem else { break }
        }
        throw KeychainError.osStatus(status)
    }

    nonisolated static func delete(account: String) throws {
        let query = itemQuery(account: account, in: try pinnedKeychain())
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.osStatus(status)
        }
    }

}

//
//  SecureCredentialManager.swift
//  glance
//
//  Two-tier storage on KeychainManager: a Touch-ID-gated session key (unwrapped once per launch) wraps an ungated encrypted
//  password blob, safe to read anytime — including the lock screen, where no app UI exists to host a Touch ID prompt.
//  Touch ID authorizes the session; nothing yet authorizes each individual unlock beyond that (face recognition will).
//

import Foundation
import CryptoKit
import LocalAuthentication

enum SecureCredentialError: LocalizedError {
    case emptyPassword
    case sessionLocked
    case encryptionFailed
    case decryptionFailed
    case sessionKeyUnavailable

    var errorDescription: String? {
        switch self {
        case .emptyPassword:
            return "Password cannot be empty."
        case .sessionLocked:
            return "Session is locked. Authenticate with Touch ID before storing or using the password."
        case .encryptionFailed:
            return "Encryption failed."
        case .decryptionFailed:
            return "Decryption failed. The stored credential may be corrupted."
        case .sessionKeyUnavailable:
            return "Glance's data was encrypted on another Mac (ex. before a migration or Time Machine restore) and can't be read here. Clear all data on the About page to set Glance up again."
        }
    }
}

extension Notification.Name {
    /// Fires whenever the cached session key changes, so anything encrypted under it (e.g. `FaceEnrollmentStore`) can reload
    /// itself instead of relying on each call site to remember to — a past bug had the sidebar's unlock forget this, leaving
    /// face unlock silently running on stale pre-unlock data.
    static let secureCredentialSessionDidChange = Notification.Name("SecureCredentialManager.sessionDidChange")
}

enum SecureCredentialManager {
    nonisolated private static let sessionKeyAccount = "sessionKey"
    nonisolated private static let passwordBlobAccount = "encryptedPassword"

    // MARK: - Session state (thread-safe via NSLock)

    nonisolated private static let sessionLock = NSLock()
    // Ventura port: upstream marked these three statics `nonisolated(unsafe)` (Swift 5.9 has no such modifier). In this
    // module a plain static of a non-isolated enum is already nonisolated, and every read and write of them still happens
    // only while holding `sessionLock`, so they stay safe to touch from any thread exactly as before.
    private static var _cachedKey: SymmetricKey?
    /// Last unlock or successful `readPassword` — what `SessionAutoLocker` compares against the idle limit. Guarded by
    /// `sessionLock` alongside the key so the two can never be observed out of step.
    private static var _lastActivityAt: Date?

    nonisolated static var isSessionUnlocked: Bool {
        sessionLock.lock(); defer { sessionLock.unlock() }
        return _cachedKey != nil
    }

    /// `nil` whenever the session is locked — there is no activity to age.
    nonisolated static var lastActivityAt: Date? {
        sessionLock.lock(); defer { sessionLock.unlock() }
        return _lastActivityAt
    }

    nonisolated private static func cachedKey() -> SymmetricKey? {
        sessionLock.lock(); defer { sessionLock.unlock() }
        return _cachedKey
    }

    nonisolated private static func setCachedKey(_ key: SymmetricKey?) {
        sessionLock.lock()
        let changed = (key != nil) != (_cachedKey != nil)
        _cachedKey = key
        _lastActivityAt = key == nil ? nil : Date()
        sessionLock.unlock()
        // Posted after releasing the lock — observers may call back into `isSessionUnlocked` (re-acquiring it) from a
        // background thread, so posting while still locked risks a real self-deadlock, not a theoretical one.
        guard changed else { return }
        NotificationCenter.default.post(name: .secureCredentialSessionDidChange, object: nil)
    }

    /// Resets the idle countdown on each successful use, so an actively-used session never auto-locks.
    nonisolated private static func recordActivity() {
        sessionLock.lock()
        if _cachedKey != nil { _lastActivityAt = Date() }
        sessionLock.unlock()
    }

    // MARK: - Generic session-key crypto (shared by passwords here and face embeddings in SecureFaceStore; requires an unlocked session)

    nonisolated static func encrypt(_ plaintext: Data) throws -> Data {
        guard let key = cachedKey() else { throw SecureCredentialError.sessionLocked }
        do {
            let sealed = try AES.GCM.seal(plaintext, using: key)
            guard let combined = sealed.combined else { throw SecureCredentialError.encryptionFailed }
            return combined
        } catch {
            throw SecureCredentialError.encryptionFailed
        }
    }

    nonisolated static func decrypt(_ ciphertext: Data) throws -> Data {
        guard let key = cachedKey() else { throw SecureCredentialError.sessionLocked }
        do {
            let sealed = try AES.GCM.SealedBox(combined: ciphertext)
            return try AES.GCM.open(sealed, using: key)
        } catch {
            throw SecureCredentialError.decryptionFailed
        }
    }

    // MARK: - Public API

    nonisolated static func hasStoredPassword() -> Bool {
        KeychainManager.exists(account: passwordBlobAccount)
    }

    /// Prompts Touch ID (or the Mac password) exactly once, then unwraps the session key — creating it Touch-ID-gated on first
    /// run. Must succeed before `savePassword`/`readPassword`.
    nonisolated static func unlockSession(reason: String) async throws {
        if cachedKey() != nil { return }

        let context = LAContext()
        do {
            _ = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            throw KeychainError.authenticationFailed
        }

        try adoptOrMintSessionKey(context: context)
    }

    /// Ventura port: serializes the keychain half of `unlockSession`. A key found with nothing encrypted under it is now
    /// replaced (see `adoptOrMintSessionKey`), so two overlapping unlocks must not each mint and cache a different key.
    nonisolated private static let unlockLock = NSLock()

    /// The keychain half of `unlockSession`, run with its already-authenticated `context`.
    ///
    /// Ventura port: upstream adopted whatever `sessionKey` item it found. Its data-protection item couldn't be planted or
    /// rewritten by another app; a login-keychain item can. Any same-user process can add the item before Glance does, and
    /// can overwrite its data later without a prompt (checked on this Mac). So a stored key is adopted only if it opens
    /// everything already encrypted under the session key. When nothing is encrypted yet, any item already there is replaced
    /// by a freshly minted key that Glance writes itself, and the write is read back and compared before it's used.
    nonisolated private static func adoptOrMintSessionKey(context: LAContext) throws {
        unlockLock.lock(); defer { unlockLock.unlock() }
        // An overlapping unlock may have finished while this one was authenticating.
        if cachedKey() != nil { return }

        // With an already-authenticated context this read can't prompt or be cancelled, so `itemNotFound` genuinely means
        // there is no key — unlike an interactive lookup, where a cancelled prompt also reported `errSecItemNotFound`.
        let storedKeyData: Data?
        do {
            storedKeyData = try KeychainManager.read(account: sessionKeyAccount, context: context)
        } catch KeychainError.itemNotFound {
            storedKeyData = nil
        }

        if hasSessionEncryptedData {
            // No key at all, but minting one is still destructive if data is already encrypted under a previous key (e.g. a
            // re-signed dev build) — refuse rather than silently render it unreadable forever. Ventura port: the same for a
            // key that doesn't open that data — it isn't the key the data was written under, so it must not be adopted.
            guard let storedKeyData,
                  try storedDataOpens(with: SymmetricKey(data: storedKeyData), context: context) else {
                setSessionKeyMissing(true)
                throw SecureCredentialError.sessionKeyUnavailable
            }
            setSessionKeyMissing(false)
            setCachedKey(SymmetricKey(data: storedKeyData))
            return
        }

        // Ventura port: nothing is encrypted yet, so replacing an existing `sessionKey` (one Glance can't vouch for) loses
        // nothing. `KeychainManager.save` deletes before adding, so the new item carries Glance's own ACL; a stray password
        // blob goes too, so no planted item is ever reused.
        try KeychainManager.delete(account: passwordBlobAccount)

        // Ventura/Intel port: stored in the login keychain without a user-presence ACL (see KeychainManager) — the
        // `evaluatePolicy` above is what gates it.
        let key = SymmetricKey(size: .bits256)
        let keyData = key.withUnsafeBytes { Data($0) }
        try KeychainManager.save(account: sessionKeyAccount, data: keyData)

        // Read back through the gated path rather than trusting the write — proves the item is really readable with this
        // authentication. Reuses `context`, so no second prompt. Ventura port: it must also still hold the key just minted.
        let data = try KeychainManager.read(account: sessionKeyAccount, context: context)
        guard data == keyData else { throw KeychainError.unexpectedData }
        setCachedKey(key)
    }

    /// Ventura port: true only if `key` opens every piece of data stored under the session key (the password blob and the
    /// face store, whichever exist). A keychain read that fails (e.g. a declined prompt) throws instead of counting as
    /// "doesn't open", so it is never reported as unreadable data.
    nonisolated private static func storedDataOpens(with key: SymmetricKey, context: LAContext) throws -> Bool {
        if KeychainManager.exists(account: passwordBlobAccount) {
            let blob = try KeychainManager.read(account: passwordBlobAccount, context: context)
            guard opens(blob, with: key) else { return false }
        }
        if SecureFaceStore.exists {
            guard let faces = SecureFaceStore.storedCiphertext(), opens(faces, with: key) else { return false }
        }
        return true
    }

    nonisolated private static func opens(_ ciphertext: Data, with key: SymmetricKey) -> Bool {
        guard let sealed = try? AES.GCM.SealedBox(combined: ciphertext),
              var plaintext = try? AES.GCM.open(sealed, using: key) else { return false }
        // Possibly the Mac password: don't leave it lying in memory.
        plaintext.resetBytes(in: 0..<plaintext.count)
        return true
    }

    /// Checked without needing the key itself, so this stays answerable precisely when the key can't be read.
    nonisolated static var hasSessionEncryptedData: Bool {
        KeychainManager.exists(account: passwordBlobAccount) || SecureFaceStore.exists
    }

    /// True once `unlockSession` has found encrypted data with no session key to read it — the state it refuses with
    /// `.sessionKeyUnavailable`. Typical after Migration Assistant or a Time Machine restore: the key is `ThisDeviceOnly` and
    /// stays on the old Mac, while the face store file (and possibly the password blob) comes across. Nothing can ever read
    /// that data again, so the only way forward is clearing it.
    ///
    /// Recorded by the unlock rather than queried, deliberately: any lookup of the user-presence session key outside an
    /// authenticated context — even an attributes-only existence check — raises its own Touch ID prompt. Only the unlock's
    /// already-authenticated read can tell "missing" apart without one.
    ///
    /// Ventura port: also set when a stored key doesn't open that data (see `adoptOrMintSessionKey`), and cleared again by
    /// an unlock that adopts a key.
    nonisolated static var isSessionKeyMissing: Bool {
        sessionLock.lock(); defer { sessionLock.unlock() }
        return _sessionKeyMissing
    }

    private static var _sessionKeyMissing = false

    nonisolated private static func setSessionKeyMissing(_ missing: Bool) {
        sessionLock.lock(); defer { sessionLock.unlock() }
        _sessionKeyMissing = missing
    }

    /// Clears the cached session key. Next save/read requires Touch ID again.
    nonisolated static func lockSession() {
        setCachedKey(nil)
    }

    /// Encrypts and stores `passwordBytes`. Requires an unlocked session —
    /// call `unlockSession(reason:)` first. Blocking; call from a background task.
    nonisolated static func savePassword(_ passwordBytes: Data) throws {
        guard !passwordBytes.isEmpty else { throw SecureCredentialError.emptyPassword }
        let combined = try encrypt(passwordBytes)
        // Ventura port: `save` deletes and re-adds rather than updating in place, so the blob always lives in an item Glance
        // created itself, never one another process planted with a readable ACL (see `KeychainManager.save`).
        try KeychainManager.save(account: passwordBlobAccount, data: combined)
    }

    /// No separate Touch ID prompt — only the session key was gated, at unlock time. Caller MUST zero the returned bytes via
    /// `.resetBytes(in:)` after use. Blocking; call from a background task.
    nonisolated static func readPassword() throws -> Data {
        guard cachedKey() != nil else { throw SecureCredentialError.sessionLocked }
        let ciphertext = try KeychainManager.read(account: passwordBlobAccount)
        let plaintext = try decrypt(ciphertext)
        // Only on success: a failed read shouldn't extend the idle window.
        recordActivity()
        return plaintext
    }

    /// Deletes both Keychain items and clears the cached session key.
    nonisolated static func deletePassword() throws {
        try KeychainManager.delete(account: passwordBlobAccount)
        try KeychainManager.delete(account: sessionKeyAccount)
        setSessionKeyMissing(false)
        setCachedKey(nil)
    }
}

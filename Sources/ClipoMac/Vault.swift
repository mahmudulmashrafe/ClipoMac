import Foundation
import CryptoKit
import Security

enum VaultError: Error {
    case keychain(OSStatus)
    case badData
}

/// Holds the AES-256 key in the macOS Keychain and encrypts/decrypts with AES-GCM.
/// The key never touches disk in plain form; the vault folder only holds ciphertext.
/// Thread-safe: used from the UI and from the background save queue.
final class Vault: @unchecked Sendable {
    static let shared = Vault()
    private let lock = NSLock()

    // Kept from the app's earlier name (ClipVault) so the existing key, and the
    // history encrypted with it, keep working after the rename.
    private let service = "com.clipvault.app"
    private let account = "vault-key"
    private var cached: SymmetricKey?

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    func key() throws -> SymmetricKey {
        lock.lock()
        defer { lock.unlock() }
        if let cached { return cached }

        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var out: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &out)

        if status == errSecSuccess, let data = out as? Data, data.count == 32 {
            let key = SymmetricKey(data: data)
            cached = key
            return key
        }

        // Only create a new key when none exists. Any other failure (e.g. the user
        // clicked "Deny" on the Keychain prompt) must NOT overwrite the old key,
        // or the existing history would become unreadable.
        guard status == errSecItemNotFound else { throw VaultError.keychain(status) }

        let newKey = SymmetricKey(size: .bits256)
        let keyData = newKey.withUnsafeBytes { Data($0) }
        var add = baseQuery
        add[kSecValueData as String] = keyData
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        add[kSecAttrLabel as String] = "ClipoMac encryption key"

        let addStatus = SecItemAdd(add as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw VaultError.keychain(addStatus) }
        cached = newKey
        return newKey
    }

    // File format v2: "CMV2" + nonce + ciphertext + tag. Each file is bound to its
    // own name as authenticated data, so encrypted files can't be swapped, renamed
    // or replayed into another slot without decryption failing.
    private static let magic = Data("CMV2".utf8)

    private static func context(_ name: String) -> Data {
        Data("ClipoMac/v2/\(name)".utf8)
    }

    /// Encrypts `data` for the file called `name` (e.g. "history.vault" or "<id>.blob").
    func encrypt(_ data: Data, for name: String) throws -> Data {
        let sealed = try AES.GCM.seal(data, using: key(), authenticating: Self.context(name))
        guard let combined = sealed.combined else { throw VaultError.badData }
        return Self.magic + combined
    }

    /// Decrypts a file. Also reads files written before format v2.
    func decrypt(_ data: Data, for name: String) throws -> Data {
        if data.starts(with: Self.magic) {
            let box = try AES.GCM.SealedBox(combined: Data(data.dropFirst(Self.magic.count)))
            return try AES.GCM.open(box, using: key(), authenticating: Self.context(name))
        }
        return try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key())
    }

    func deleteKey() {
        lock.lock()
        defer { lock.unlock() }
        SecItemDelete(baseQuery as CFDictionary)
        cached = nil
    }
}

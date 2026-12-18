import CryptoKit
import Foundation
import KeychainAccess

/// Abstraction over vehicle pairing key storage (backed by KeychainAccess on iOS/macOS, or in-memory for tests).
public protocol PairingKeyStoring: Sendable {
    func save(vehicleKey: String, key16: Data) throws
    func load(vehicleKey: String) -> Data?
    func delete(vehicleKey: String) throws
}

/// Keychain-backed 16-byte vehicle pairing key store using open-source `kishikawakatsumi/KeychainAccess`.
/// Because iOS CoreBluetooth hides hardware MAC addresses, keys are indexed by the vehicle's 14-char SN
/// (or peripheral UUID fallback), hashed with SHA-256 prefix matching the Android design.
public final class KeychainPairingKeyStore: PairingKeyStoring, @unchecked Sendable {
    public enum StoreError: LocalizedError {
        case invalidKeyLength

        public var errorDescription: String? {
            "Pairing key must be exactly 16 bytes"
        }
    }

    private let keychain: Keychain

    public init(service: String = "com.reawork.tftpatcher.pairing.v2") {
        self.keychain = Keychain(service: service)
            .accessibility(.afterFirstUnlockThisDeviceOnly)
    }

    public func save(vehicleKey: String, key16: Data) throws {
        guard key16.count == 16 else { throw StoreError.invalidKeyLength }
        try keychain.set(key16, key: Self.hashedAccountKey(vehicleKey))
    }

    public func load(vehicleKey: String) -> Data? {
        guard let data = try? keychain.getData(Self.hashedAccountKey(vehicleKey)),
              data.count == 16 else {
            return nil
        }
        return data
    }

    public func delete(vehicleKey: String) throws {
        try keychain.remove(Self.hashedAccountKey(vehicleKey))
    }

    public static func hashedAccountKey(_ rawKey: String) -> String {
        let normalized = rawKey.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let digest = SHA256.hash(data: Data(normalized.utf8))
        return digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}

/// Thread-safe in-memory pairing key store for unit testing without macOS/iOS Keychain prompts.
public final class InMemoryPairingKeyStore: PairingKeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Data] = [:]

    public init() {}

    public func save(vehicleKey: String, key16: Data) throws {
        guard key16.count == 16 else { throw KeychainPairingKeyStore.StoreError.invalidKeyLength }
        lock.lock()
        defer { lock.unlock() }
        storage[KeychainPairingKeyStore.hashedAccountKey(vehicleKey)] = key16
    }

    public func load(vehicleKey: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return storage[KeychainPairingKeyStore.hashedAccountKey(vehicleKey)]
    }

    public func delete(vehicleKey: String) throws {
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: KeychainPairingKeyStore.hashedAccountKey(vehicleKey))
    }
}

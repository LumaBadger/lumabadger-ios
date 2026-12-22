import Foundation
import Security

public enum TokenStoreError: Error, LocalizedError, Sendable {
    case keychain(status: Int32)

    public var errorDescription: String? {
        switch self {
        case let .keychain(status):
            return "Keychain operation failed with status \(status)."
        }
    }
}

/// Stores the per-server client token returned by PIN pairing.
public protocol TokenStore: Sendable {
    func saveToken(_ token: String, for serverID: UUID) throws
    func token(for serverID: UUID) throws -> String?
    func removeToken(for serverID: UUID) throws
}

public struct KeychainTokenStore: TokenStore {
    public let service: String

    public init(service: String = "org.lumabadger.client-token") {
        self.service = service
    }

    public func saveToken(_ token: String, for serverID: UUID) throws {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverID.uuidString
        ]
        SecItemDelete(base as CFDictionary)

        var attributes = base
        attributes[kSecValueData as String] = Data(token.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw TokenStoreError.keychain(status: status)
        }
    }

    public func token(for serverID: UUID) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverID.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw TokenStoreError.keychain(status: status)
        }
        return String(data: data, encoding: .utf8)
    }

    public func removeToken(for serverID: UUID) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: serverID.uuidString
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw TokenStoreError.keychain(status: status)
        }
    }
}

/// Lightweight token store for tests and SwiftUI previews.
public final class InMemoryTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: [UUID: String] = [:]

    public init() {}

    public func saveToken(_ token: String, for serverID: UUID) throws {
        lock.lock()
        defer { lock.unlock() }
        tokens[serverID] = token
    }

    public func token(for serverID: UUID) throws -> String? {
        lock.lock()
        defer { lock.unlock() }
        return tokens[serverID]
    }

    public func removeToken(for serverID: UUID) throws {
        lock.lock()
        defer { lock.unlock() }
        tokens[serverID] = nil
    }
}

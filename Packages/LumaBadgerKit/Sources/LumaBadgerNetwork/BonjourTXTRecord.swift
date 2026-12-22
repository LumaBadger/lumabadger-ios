import Foundation

/// The identity metadata a server publishes in its Bonjour TXT record. Only
/// the three fixed keys are read, so an unauthenticated TXT record can never
/// supply an endpoint address.
public struct BonjourTXTRecord: Hashable, Sendable {
    /// The only TXT keys the client reads.
    public static let supportedKeys = ["server_id", "version", "requires_auth"]

    public var serverID: String?
    public var version: String?
    public var requiresPairing: Bool?

    public init(
        serverID: String? = nil,
        version: String? = nil,
        requiresPairing: Bool? = nil
    ) {
        self.serverID = serverID
        self.version = version
        self.requiresPairing = requiresPairing
    }

    /// Reads the fixed keys from a TXT record. Every other key is ignored.
    public init(entries: [String: String]) {
        serverID = entries["server_id"]
        version = entries["version"]
        requiresPairing = entries["requires_auth"].map {
            ["1", "true", "yes"].contains($0.lowercased())
        }
    }
}

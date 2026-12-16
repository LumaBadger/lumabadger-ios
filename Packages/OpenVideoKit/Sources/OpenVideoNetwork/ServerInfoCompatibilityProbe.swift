import Foundation

/// A lenient view of the server info response.
///
/// The contract requires `capability_version`, but a server that predates that
/// field must not crash the client. This probe reads the fields the client
/// needs to decide whether it can talk to the server, and ignores everything
/// else.
public struct ServerInfoCompatibilityProbe: Decodable, Hashable, Sendable {
    public var serverID: String?
    public var name: String?
    public var version: String?
    public var capabilityVersion: Int?

    public init(
        serverID: String? = nil,
        name: String? = nil,
        version: String? = nil,
        capabilityVersion: Int? = nil
    ) {
        self.serverID = serverID
        self.name = name
        self.version = version
        self.capabilityVersion = capabilityVersion
    }

    /// Whether the payload looks like a server info response.
    public var identifiesServer: Bool {
        serverID != nil || name != nil
    }

    private enum CodingKeys: String, CodingKey {
        case serverID
        case name
        case version
        case capabilityVersion
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.serverID = try? container.decode(String.self, forKey: .serverID)
        self.name = try? container.decode(String.self, forKey: .name)
        self.version = try? container.decode(String.self, forKey: .version)
        self.capabilityVersion = try? container.decode(Int.self, forKey: .capabilityVersion)
    }
}

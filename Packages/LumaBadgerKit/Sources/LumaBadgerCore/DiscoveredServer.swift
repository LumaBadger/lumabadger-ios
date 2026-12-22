import Foundation

public struct DiscoveredServer: Identifiable, Hashable, Sendable {
    public var serviceName: String
    public var domain: String
    public var serverID: String?
    public var version: String?
    public var requiresPairing: Bool?

    public var id: String { serverID ?? "\(serviceName).\(domain)" }

    public var displayName: String { serviceName }

    public init(
        serviceName: String,
        domain: String,
        serverID: String? = nil,
        version: String? = nil,
        requiresPairing: Bool? = nil
    ) {
        self.serviceName = serviceName
        self.domain = domain
        self.serverID = serverID
        self.version = version
        self.requiresPairing = requiresPairing
    }
}

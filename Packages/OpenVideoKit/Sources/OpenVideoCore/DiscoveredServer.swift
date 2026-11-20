import Foundation

public struct DiscoveredServer: Identifiable, Hashable, Sendable {
    public var serviceName: String
    public var domain: String

    public var id: String { "\(serviceName).\(domain)" }

    public var displayName: String { serviceName }

    public init(serviceName: String, domain: String) {
        self.serviceName = serviceName
        self.domain = domain
    }
}

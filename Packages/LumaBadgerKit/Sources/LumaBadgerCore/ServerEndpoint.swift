import Foundation

/// How a saved server endpoint was discovered or entered.
public enum ServerEndpointKind: String, Codable, Hashable, Sendable {
    case bonjour
    case lan
    case external
    case manual
    case legacy

    public var title: String {
        switch self {
        case .bonjour:
            return "Bonjour"
        case .lan:
            return "Local Network"
        case .external:
            return "External"
        case .manual:
            return "Manual"
        case .legacy:
            return "Saved"
        }
    }
}

/// One address the client can try when connecting to a saved server.
public struct ServerEndpoint: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var url: URL
    public var kind: ServerEndpointKind
    public var label: String?
    public var addedByUser: Bool
    public var lastSucceededAt: Date?
    public var lastFailedAt: Date?

    public init(
        id: UUID = UUID(),
        url: URL,
        kind: ServerEndpointKind,
        label: String? = nil,
        addedByUser: Bool = false,
        lastSucceededAt: Date? = nil,
        lastFailedAt: Date? = nil
    ) {
        self.id = id
        self.url = url
        self.kind = kind
        self.label = label
        self.addedByUser = addedByUser
        self.lastSucceededAt = lastSucceededAt
        self.lastFailedAt = lastFailedAt
    }

    public var displayName: String {
        if let label, !label.isEmpty {
            return label
        }
        return kind.title
    }
}

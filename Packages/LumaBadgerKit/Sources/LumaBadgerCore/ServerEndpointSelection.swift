import Foundation

/// The network conditions that influence which saved address the client
/// should try first.
public struct ServerEndpointSelectionContext: Hashable, Sendable {
    public var isLocalNetworkAvailable: Bool
    public var isExpensive: Bool
    public var isConstrained: Bool

    public init(
        isLocalNetworkAvailable: Bool = true,
        isExpensive: Bool = false,
        isConstrained: Bool = false
    ) {
        self.isLocalNetworkAvailable = isLocalNetworkAvailable
        self.isExpensive = isExpensive
        self.isConstrained = isConstrained
    }

    public static let localNetwork = ServerEndpointSelectionContext()
    public static let remoteNetwork = ServerEndpointSelectionContext(isLocalNetworkAvailable: false)
}

/// Orders saved addresses for a connection attempt. There is no permanent
/// Bonjour-first or DNS-first rule: the most recently successful address is
/// preferred, then addresses that suit the current network, while addresses
/// that failed recently move to the back.
public enum ServerEndpointSelection {
    /// Orders saved addresses for a connection attempt. `preferring` places an
    /// explicitly chosen endpoint first; the remaining candidates keep the
    /// normal order and are only used if the preferred address fails.
    public static func ordered(
        _ endpoints: [ServerEndpoint],
        context: ServerEndpointSelectionContext,
        preferring preferredEndpointID: UUID? = nil
    ) -> [ServerEndpoint] {
        var ordered = endpoints.enumerated()
            .sorted { lhs, rhs in
                let left = rank(lhs.element, context: context)
                let right = rank(rhs.element, context: context)
                if left.group != right.group { return left.group < right.group }
                if left.date != right.date { return left.date < right.date }
                if left.kind != right.kind { return left.kind < right.kind }
                return lhs.offset < rhs.offset
            }
            .map(\.element)

        if let preferredEndpointID,
           let index = ordered.firstIndex(where: { $0.id == preferredEndpointID }) {
            ordered.insert(ordered.remove(at: index), at: 0)
        }
        return ordered
    }

    private static func rank(
        _ endpoint: ServerEndpoint,
        context: ServerEndpointSelectionContext
    ) -> (group: Int, date: TimeInterval, kind: Int) {
        let kind = kindRank(endpoint.kind, context: context)

        if let succeeded = endpoint.lastSucceededAt, succeeded > (endpoint.lastFailedAt ?? .distantPast) {
            return (0, -succeeded.timeIntervalSince1970, kind)
        }
        if let failed = endpoint.lastFailedAt {
            return (2, failed.timeIntervalSince1970, kind)
        }
        return (1, 0, kind)
    }

    private static func kindRank(
        _ kind: ServerEndpointKind,
        context: ServerEndpointSelectionContext
    ) -> Int {
        if context.isLocalNetworkAvailable {
            switch kind {
            case .bonjour: return 0
            case .legacy: return 1
            case .lan: return 2
            case .manual: return 3
            case .external: return 4
            }
        }

        switch kind {
        case .external: return 0
        case .manual: return 1
        case .legacy: return 2
        case .bonjour: return 3
        case .lan: return 4
        }
    }
}

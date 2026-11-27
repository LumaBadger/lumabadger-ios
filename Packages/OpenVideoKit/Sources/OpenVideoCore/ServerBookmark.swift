import Foundation

/// A persisted connection to an OpenVideo server.
public struct ServerBookmark: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var baseURL: URL
    public var endpoints: [ServerEndpoint]
    public var activeEndpointID: UUID?
    public var bonjourServiceName: String?
    public var bonjourDomain: String?
    public var serverID: String?
    public var deviceID: String?
    public var createdAt: Date
    public var lastUsedAt: Date?

    public init(
        id: UUID = UUID(),
        name: String,
        baseURL: URL,
        endpoints: [ServerEndpoint] = [],
        activeEndpointID: UUID? = nil,
        bonjourServiceName: String? = nil,
        bonjourDomain: String? = nil,
        serverID: String? = nil,
        deviceID: String? = nil,
        createdAt: Date = Date(),
        lastUsedAt: Date? = nil
    ) {
        self.id = id
        self.name = name

        var resolvedEndpoints = endpoints
        if resolvedEndpoints.isEmpty {
            resolvedEndpoints = [ServerEndpoint(url: baseURL, kind: .legacy)]
        }

        let activeID = activeEndpointID.flatMap { requested in
            resolvedEndpoints.first { $0.id == requested }?.id
        } ?? resolvedEndpoints.first { $0.url == baseURL }?.id
            ?? resolvedEndpoints[0].id

        self.endpoints = resolvedEndpoints
        self.activeEndpointID = activeID
        self.baseURL = resolvedEndpoints.first { $0.id == activeID }?.url ?? baseURL
        self.bonjourServiceName = bonjourServiceName
        self.bonjourDomain = bonjourDomain
        self.serverID = serverID
        self.deviceID = deviceID
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
    }

    public var activeEndpoint: ServerEndpoint? {
        guard let activeEndpointID else { return nil }
        return endpoints.first { $0.id == activeEndpointID }
    }

    @discardableResult
    public mutating func addEndpoint(
        url: URL,
        kind: ServerEndpointKind,
        label: String? = nil,
        addedByUser: Bool = false,
        makeActive: Bool = false
    ) -> ServerEndpoint {
        if let index = endpoints.firstIndex(where: { $0.url == url }) {
            endpoints[index].kind = kind
            if let label, !label.isEmpty {
                endpoints[index].label = label
            }
            endpoints[index].addedByUser = endpoints[index].addedByUser || addedByUser
            if makeActive {
                activateEndpoint(at: index)
            }
            return endpoints[index]
        }

        let endpoint = ServerEndpoint(
            url: url,
            kind: kind,
            label: label,
            addedByUser: addedByUser
        )
        endpoints.append(endpoint)
        if makeActive || activeEndpointID == nil {
            activeEndpointID = endpoint.id
            baseURL = endpoint.url
        }
        return endpoint
    }

    @discardableResult
    public mutating func setActiveEndpoint(id: UUID) -> Bool {
        guard let index = endpoints.firstIndex(where: { $0.id == id }) else { return false }
        activateEndpoint(at: index)
        return true
    }

    /// Replaces the active address and records it as a user-supplied endpoint.
    public mutating func setActiveAddress(_ url: URL, kind: ServerEndpointKind = .manual) {
        _ = addEndpoint(url: url, kind: kind, addedByUser: true, makeActive: true)
    }

    /// Changes a saved endpoint's address or label without affecting its
    /// identity. Changing the URL records it as user-edited and clears its
    /// connection history, since the previous result no longer applies.
    @discardableResult
    public mutating func updateEndpoint(
        id: UUID,
        url: URL,
        label: String?
    ) -> Bool {
        guard let index = endpoints.firstIndex(where: { $0.id == id }),
              !endpoints.contains(where: { $0.id != id && $0.url == url }) else {
            return false
        }

        let trimmedLabel = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedLabel = trimmedLabel?.isEmpty == false ? trimmedLabel : nil
        let urlChanged = endpoints[index].url != url
        endpoints[index].url = url
        endpoints[index].label = resolvedLabel
        if urlChanged {
            endpoints[index].kind = .manual
            endpoints[index].addedByUser = true
            endpoints[index].lastSucceededAt = nil
            endpoints[index].lastFailedAt = nil
            if activeEndpointID == id {
                baseURL = url
            }
        }
        return true
    }

    @discardableResult
    public mutating func removeEndpoint(id: UUID) -> Bool {
        guard endpoints.count > 1,
              let index = endpoints.firstIndex(where: { $0.id == id }) else {
            return false
        }

        let wasActive = endpoints[index].id == activeEndpointID
        endpoints.remove(at: index)

        if wasActive || activeEndpointID == nil {
            let next = endpoints[0]
            activeEndpointID = next.id
            baseURL = next.url
        }
        return true
    }

    public mutating func recordEndpointResult(
        id: UUID,
        succeeded: Bool,
        at date: Date = Date()
    ) {
        guard let index = endpoints.firstIndex(where: { $0.id == id }) else { return }
        if succeeded {
            endpoints[index].lastSucceededAt = date
        } else {
            endpoints[index].lastFailedAt = date
        }
    }

    private mutating func activateEndpoint(at index: Int) {
        let endpoint = endpoints[index]
        activeEndpointID = endpoint.id
        baseURL = endpoint.url
    }
}

extension ServerBookmark {
    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case baseURL
        case endpoints
        case activeEndpointID
        case bonjourServiceName
        case bonjourDomain
        case serverID
        case deviceID
        case createdAt
        case lastUsedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let baseURL = try container.decode(URL.self, forKey: .baseURL)
        let endpoints = try container.decodeIfPresent([ServerEndpoint].self, forKey: .endpoints) ?? []
        let activeEndpointID = try container.decodeIfPresent(UUID.self, forKey: .activeEndpointID)

        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            baseURL: baseURL,
            endpoints: endpoints,
            activeEndpointID: activeEndpointID,
            bonjourServiceName: try container.decodeIfPresent(String.self, forKey: .bonjourServiceName),
            bonjourDomain: try container.decodeIfPresent(String.self, forKey: .bonjourDomain),
            serverID: try container.decodeIfPresent(String.self, forKey: .serverID),
            deviceID: try container.decodeIfPresent(String.self, forKey: .deviceID),
            createdAt: try container.decode(Date.self, forKey: .createdAt),
            lastUsedAt: try container.decodeIfPresent(Date.self, forKey: .lastUsedAt)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(baseURL, forKey: .baseURL)
        try container.encode(endpoints, forKey: .endpoints)
        try container.encodeIfPresent(activeEndpointID, forKey: .activeEndpointID)
        try container.encodeIfPresent(bonjourServiceName, forKey: .bonjourServiceName)
        try container.encodeIfPresent(bonjourDomain, forKey: .bonjourDomain)
        try container.encodeIfPresent(serverID, forKey: .serverID)
        try container.encodeIfPresent(deviceID, forKey: .deviceID)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(lastUsedAt, forKey: .lastUsedAt)
    }
}

import Foundation

/// A persisted connection to an OpenVideo server.
public struct ServerBookmark: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var baseURL: URL
    public var serverID: String?
    public var deviceID: String?
    public var createdAt: Date
    public var lastUsedAt: Date?

    public init(
        id: UUID = UUID(),
        name: String,
        baseURL: URL,
        serverID: String? = nil,
        deviceID: String? = nil,
        createdAt: Date = Date(),
        lastUsedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.serverID = serverID
        self.deviceID = deviceID
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
    }
}

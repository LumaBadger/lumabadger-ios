import Foundation
import OpenVideoCore

public struct APIConfiguration: Hashable, Sendable {
    public var baseURL: URL
    public var token: String?

    public init(baseURL: URL, token: String? = nil) {
        self.baseURL = baseURL
        self.token = token
    }

    public func withToken(_ token: String?) -> APIConfiguration {
        APIConfiguration(baseURL: baseURL, token: token)
    }
}

public struct ServerInfo: Codable, Hashable, Sendable {
    public var id: String?
    public var name: String
    public var version: String?
    public var pairingRequired: Bool?
    public var pairingAvailable: Bool?
    public var capabilities: [String]

    public init(
        id: String? = nil,
        name: String,
        version: String? = nil,
        pairingRequired: Bool? = nil,
        pairingAvailable: Bool? = nil,
        capabilities: [String] = []
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.pairingRequired = pairingRequired
        self.pairingAvailable = pairingAvailable
        self.capabilities = capabilities
    }
}

public struct PairResponse: Codable, Hashable, Sendable {
    public var clientToken: String
    public var deviceID: String?
    public var deviceName: String?
    public var serverName: String?
    public var serverID: String?

    public init(
        clientToken: String,
        deviceID: String? = nil,
        deviceName: String? = nil,
        serverName: String? = nil,
        serverID: String? = nil
    ) {
        self.clientToken = clientToken
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.serverName = serverName
        self.serverID = serverID
    }

    private enum CodingKeys: String, CodingKey {
        case clientToken
        case deviceID = "deviceId"
        case deviceName
        case serverName
        case serverID = "serverId"
    }
}

struct PairRequest: Encodable, Sendable {
    let pin: String
    let deviceName: String

    enum CodingKeys: String, CodingKey {
        case pin
        case deviceName = "device_name"
    }
}

struct HistoryUpdate: Encodable, Sendable {
    let positionSeconds: Double
    let durationSeconds: Double

    enum CodingKeys: String, CodingKey {
        case positionSeconds = "position_seconds"
        case durationSeconds = "duration_seconds"
    }
}

struct HistoryResponse: Decodable, Sendable {
    let items: [HistoryEntry]
}

struct ErrorEnvelope: Decodable, Sendable {
    let error: String?
    let message: String?
}

import Foundation

/// A device that has been paired with the LumaBadger server.
public struct PairedDevice: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var deviceName: String
    public var pairedAt: Date
    public var lastSeenAt: Date

    public init(id: String, deviceName: String, pairedAt: Date, lastSeenAt: Date) {
        self.id = id
        self.deviceName = deviceName
        self.pairedAt = pairedAt
        self.lastSeenAt = lastSeenAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case deviceName
        case pairedAt
        case lastSeenAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        deviceName = try container.decode(String.self, forKey: .deviceName)
        pairedAt = Date(timeIntervalSince1970: try container.decode(Double.self, forKey: .pairedAt))
        lastSeenAt = Date(timeIntervalSince1970: try container.decode(Double.self, forKey: .lastSeenAt))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(deviceName, forKey: .deviceName)
        try container.encode(pairedAt.timeIntervalSince1970, forKey: .pairedAt)
        try container.encode(lastSeenAt.timeIntervalSince1970, forKey: .lastSeenAt)
    }
}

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

/// Audio containers and codecs the server can play without transcoding.
public struct AudioCapabilities: Codable, Hashable, Sendable {
    public var containers: [String]
    public var codecs: [String]

    public init(containers: [String] = [], codecs: [String] = []) {
        self.containers = containers
        self.codecs = codecs
    }

    public func supportsContainer(_ container: String) -> Bool {
        let normalized = container.lowercased()
        return containers.contains { candidate in
            let value = candidate.lowercased()
            if value == normalized { return true }
            let pair = Set([value, normalized])
            return pair == ["aac", "adts"] || pair == ["aif", "aiff"]
        }
    }

    public func supportsCodec(_ codec: String) -> Bool {
        let normalized = codec.lowercased()
        return codecs.contains { candidate in
            let value = candidate.lowercased()
            if value == normalized { return true }
            return value == "pcm" && normalized.hasPrefix("pcm_")
        }
    }
}

public enum ServerCapability: String, Sendable {
    case sourceBrowsing = "source_browsing"
    case hlsTranscoding = "hls_transcoding"
    case devicePairing = "device_pairing"
    case qualitySelection = "quality_selection"
    case imageBrowsing = "image_browsing"
    case downloads = "downloads"
    case downloadJobs = "download_jobs"
    case subtitles = "subtitles"
}

public struct ServerInfo: Codable, Hashable, Sendable {
    public var id: String?
    public var name: String
    public var version: String?
    public var pairingRequired: Bool?
    public var pairingAvailable: Bool?
    public var capabilities: [String]
    public var capabilityVersion: Int?
    public var audioCapabilities: AudioCapabilities?

    public init(
        id: String? = nil,
        name: String,
        version: String? = nil,
        pairingRequired: Bool? = nil,
        pairingAvailable: Bool? = nil,
        capabilities: [String] = [],
        capabilityVersion: Int? = nil,
        audioCapabilities: AudioCapabilities? = nil
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.pairingRequired = pairingRequired
        self.pairingAvailable = pairingAvailable
        self.capabilities = capabilities
        self.capabilityVersion = capabilityVersion
        self.audioCapabilities = audioCapabilities
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case serverID = "serverId"
        case name
        case version
        case pairingRequired
        case pairingAvailable
        case capabilities
        case capabilityVersion
        case audioCapabilities
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id)
            ?? container.decodeIfPresent(String.self, forKey: .serverID)
        name = try container.decode(String.self, forKey: .name)
        version = try container.decodeIfPresent(String.self, forKey: .version)
        pairingRequired = try container.decodeIfPresent(Bool.self, forKey: .pairingRequired)
        pairingAvailable = try container.decodeIfPresent(Bool.self, forKey: .pairingAvailable)
        capabilities = try container.decodeIfPresent([String].self, forKey: .capabilities) ?? []
        capabilityVersion = try container.decodeIfPresent(Int.self, forKey: .capabilityVersion)
        audioCapabilities = try container.decodeIfPresent(AudioCapabilities.self, forKey: .audioCapabilities)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(version, forKey: .version)
        try container.encodeIfPresent(pairingRequired, forKey: .pairingRequired)
        try container.encodeIfPresent(pairingAvailable, forKey: .pairingAvailable)
        try container.encode(capabilities, forKey: .capabilities)
        try container.encodeIfPresent(capabilityVersion, forKey: .capabilityVersion)
        try container.encodeIfPresent(audioCapabilities, forKey: .audioCapabilities)
    }

    /// Whether the server advertises native (non-transcoded) playback for the
    /// given audio container and optional codec.
    public func supportsAudio(container: String, codec: String? = nil) -> Bool {
        guard let audioCapabilities, audioCapabilities.supportsContainer(container) else {
            return false
        }
        if let codec {
            return audioCapabilities.supportsCodec(codec)
        }
        return true
    }

    /// Conversion-and-download jobs require both the capability flag and the
    /// server's advertised API version.
    public var supportsDownloadJobs: Bool {
        guard let capabilityVersion, capabilityVersion >= 4 else { return false }
        return capabilities.contains(ServerCapability.downloadJobs.rawValue)
    }

    public func supports(_ capability: ServerCapability) -> Bool {
        switch capability {
        case .qualitySelection:
            return capabilities.contains { ["quality_selection", "adaptive_hls", "quality"].contains($0) }
        case .imageBrowsing:
            return capabilities.contains { ["image_browsing", "images"].contains($0) }
        default:
            return capabilities.contains(capability.rawValue)
        }
    }
}

/// One endpoint advertised by the server.
public struct AdvertisedServerEndpoint: Codable, Hashable, Sendable {
    public var url: URL
    public var kind: String?
    public var label: String?

    public init(url: URL, kind: String? = nil, label: String? = nil) {
        self.url = url
        self.kind = kind
        self.label = label
    }

    public func model() -> ServerEndpoint {
        let kind = ServerEndpointKind(rawValue: kind?.lowercased() ?? "") ?? .external
        return ServerEndpoint(url: url, kind: kind, label: label)
    }
}

/// The authenticated endpoint list exposed by newer servers. Older servers
/// return 404, which callers should treat as "no advertised endpoints".
public struct ServerEndpointsResponse: Codable, Hashable, Sendable {
    public var serverID: String?
    public var endpoints: [AdvertisedServerEndpoint]

    public init(serverID: String? = nil, endpoints: [AdvertisedServerEndpoint] = []) {
        self.serverID = serverID
        self.endpoints = endpoints
    }

    private enum CodingKeys: String, CodingKey {
        case serverID = "serverId"
        case endpoints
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
    let detail: String?
    let code: String?
    let errorCode: String?

    var displayMessage: String? {
        error ?? message ?? detail
    }

    /// The machine-readable code used by the download job endpoints.
    var machineCode: String? {
        code ?? errorCode
    }

    /// The human-readable message, preferring explicit message fields over a
    /// bare `error` value that may itself be a machine code.
    var userMessage: String? {
        message ?? detail ?? error
    }

    private enum CodingKeys: String, CodingKey {
        case error
        case message
        case detail
        case code
        case errorCode = "error_code"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        error = try? container.decodeIfPresent(String.self, forKey: .error)
        message = try? container.decodeIfPresent(String.self, forKey: .message)
        detail = try? container.decodeIfPresent(String.self, forKey: .detail)
        code = try? container.decodeIfPresent(String.self, forKey: .code)
        errorCode = try? container.decodeIfPresent(String.self, forKey: .errorCode)
    }
}

import Foundation
import LumaBadgerCore

public struct APIConfiguration: Hashable, Sendable {
    public var baseURL: URL
    public var token: String?

    public init(baseURL: URL, token: String? = nil) {
        self.baseURL = baseURL
        self.token = token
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
    case downloadQualityRenditions = "download_quality_renditions"
    case subtitles = "subtitles"
}

public struct ServerInfo: Codable, Hashable, Sendable {
    public var serverID: String
    public var name: String
    public var version: String
    public var pairingRequired: Bool
    public var pairingAvailable: Bool
    public var capabilityVersion: Int
    public var capabilities: [String]
    public var audioCapabilities: AudioCapabilities

    public init(
        serverID: String,
        name: String,
        version: String,
        pairingRequired: Bool,
        pairingAvailable: Bool,
        capabilityVersion: Int,
        capabilities: [String] = [],
        audioCapabilities: AudioCapabilities = AudioCapabilities()
    ) {
        self.serverID = serverID
        self.name = name
        self.version = version
        self.pairingRequired = pairingRequired
        self.pairingAvailable = pairingAvailable
        self.capabilityVersion = capabilityVersion
        self.capabilities = capabilities
        self.audioCapabilities = audioCapabilities
    }

    private enum CodingKeys: String, CodingKey {
        case serverID = "serverId"
        case name
        case version
        case pairingRequired
        case pairingAvailable
        case capabilityVersion
        case capabilities
        case audioCapabilities
    }

    /// Whether the server advertises native (non-transcoded) playback for the
    /// given audio container and optional codec.
    public func supportsAudio(container: String, codec: String? = nil) -> Bool {
        guard audioCapabilities.supportsContainer(container) else {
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
        guard capabilityVersion >= 4 else { return false }
        return capabilities.contains(ServerCapability.downloadJobs.rawValue)
    }

    /// Explicit streaming renditions require the version-6 wire values and
    /// the server's quality-selection capability.
    public var supportsExplicitStreamingQuality: Bool {
        capabilityVersion >= 6 && supports(.qualitySelection)
    }

    /// Download renditions require both download jobs and the explicit
    /// `480p`/`720p`/`1080p` capability introduced in version 6.
    public var supportsDownloadQualityRenditions: Bool {
        guard capabilityVersion >= 6, supportsDownloadJobs else { return false }
        return capabilities.contains(ServerCapability.downloadQualityRenditions.rawValue)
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
    public var url: String
    public var kind: String
    public var label: String

    public init(url: String, kind: String, label: String) {
        self.url = url
        self.kind = kind
        self.label = label
    }

    /// The advertised address when it is an absolute URL with a scheme and a
    /// host. The wire format carries a plain string, so unusable values are
    /// reported as missing instead of failing the whole response.
    public var validatedURL: URL? {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let candidate = URL(string: trimmed),
              let scheme = candidate.scheme?.lowercased(),
              !scheme.isEmpty,
              candidate.host != nil else {
            return nil
        }
        return candidate
    }

    /// The saved endpoint for this advertisement, or `nil` when the address
    /// cannot be used.
    public func model() -> ServerEndpoint? {
        guard let url = validatedURL else { return nil }
        let kind = ServerEndpointKind(rawValue: kind.lowercased()) ?? .external
        return ServerEndpoint(url: url, kind: kind, label: label)
    }
}

/// The authenticated endpoint list exposed by newer servers.
public struct ServerEndpointsResponse: Codable, Hashable, Sendable {
    public var serverID: String
    public var endpoints: [AdvertisedServerEndpoint]

    public init(serverID: String, endpoints: [AdvertisedServerEndpoint] = []) {
        self.serverID = serverID
        self.endpoints = endpoints
    }

    private enum CodingKeys: String, CodingKey {
        case serverID = "serverId"
        case endpoints
    }
}

/// The response to `POST /api/v1/auth/pair`. `paired_at` is Unix epoch seconds.
public struct PairedDeviceResponse: Decodable, Hashable, Sendable {
    public var id: String
    public var deviceName: String
    public var clientToken: String
    public var pairedAt: Date

    /// The identity of the server that issued the token. Reported since
    /// contract v11.3.0 and optional so older servers still pair.
    public var serverID: String?

    public init(
        id: String,
        deviceName: String,
        clientToken: String,
        pairedAt: Date,
        serverID: String? = nil
    ) {
        self.id = id
        self.deviceName = deviceName
        self.clientToken = clientToken
        self.pairedAt = pairedAt
        self.serverID = serverID
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case deviceName
        case clientToken
        case pairedAt
        case serverID = "serverId"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.deviceName = try container.decode(String.self, forKey: .deviceName)
        self.clientToken = try container.decode(String.self, forKey: .clientToken)
        let epoch = try container.decode(Int.self, forKey: .pairedAt)
        self.pairedAt = Date(timeIntervalSince1970: Double(epoch))
        self.serverID = try container.decodeIfPresent(String.self, forKey: .serverID)
    }
}

/// The response to `POST /api/v1/auth/pin`. `expires_at` is Unix epoch seconds.
public struct PinResponse: Codable, Hashable, Sendable {
    public var pin: String
    public var expiresAt: Int
    public var expiresInSeconds: Int

    /// The identity of the server that issued the PIN. Reported since contract
    /// v11.3.0 and optional so older servers still pair.
    public var serverID: String?

    public init(
        pin: String,
        expiresAt: Int,
        expiresInSeconds: Int,
        serverID: String? = nil
    ) {
        self.pin = pin
        self.expiresAt = expiresAt
        self.expiresInSeconds = expiresInSeconds
        self.serverID = serverID
    }

    private enum CodingKeys: String, CodingKey {
        case pin
        case expiresAt
        case expiresInSeconds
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

struct HistoryListing: Decodable, Sendable {
    let items: [HistoryEntry]
    let total: Int
    let offset: Int
    let limit: Int
    let hasMore: Bool
}

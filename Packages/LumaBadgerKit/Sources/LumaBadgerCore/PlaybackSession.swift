import Foundation

public enum PlaybackMode: String, Codable, Sendable {
    case direct
    case hls
}

public struct SubtitleTrack: Identifiable, Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case embedded
        case sidecar

        public init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            self = Kind(rawValue: raw) ?? .embedded
        }
    }

    public var id: String
    public var kind: Kind
    public var language: String?
    public var label: String?
    public var codec: String?
    public var url: URL

    public init(
        id: String,
        label: String? = nil,
        language: String? = nil,
        url: URL,
        kind: Kind = .embedded,
        codec: String? = nil
    ) {
        self.id = id
        self.label = label
        self.language = language
        self.url = url
        self.kind = kind
        self.codec = codec
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case kind
        case language
        case label
        case codec
        case url
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.kind = try container.decode(Kind.self, forKey: .kind)
        self.language = try container.decode(String?.self, forKey: .language)
        self.label = try container.decode(String?.self, forKey: .label)
        self.codec = try container.decode(String?.self, forKey: .codec)
        self.url = try container.decode(URL.self, forKey: .url)
    }
}

/// The server's answer to a playback negotiation request.
public struct PlaybackSession: Codable, Hashable, Sendable {
    public var mediaID: String
    public var mode: PlaybackMode
    public var url: URL
    public var sessionID: String?
    public var videoEncoder: String?
    public var remux: Bool
    public var audioOnly: Bool
    public var startSeconds: Double
    public var subtitles: [SubtitleTrack]
    public var resumePositionSeconds: Double
    public var durationSeconds: Double?

    private enum CodingKeys: String, CodingKey {
        case mediaID = "mediaId"
        case mode
        case url
        case sessionID = "sessionId"
        case videoEncoder
        case remux
        case audioOnly
        case startSeconds
        case subtitles
        case resumePositionSeconds
        case durationSeconds
    }

    public init(
        mediaID: String,
        mode: PlaybackMode,
        url: URL,
        sessionID: String? = nil,
        videoEncoder: String? = nil,
        remux: Bool = false,
        audioOnly: Bool = false,
        startSeconds: Double = 0,
        subtitles: [SubtitleTrack] = [],
        resumePositionSeconds: Double = 0,
        durationSeconds: Double? = nil
    ) {
        self.mediaID = mediaID
        self.mode = mode
        self.url = url
        self.sessionID = sessionID
        self.videoEncoder = videoEncoder
        self.remux = remux
        self.audioOnly = audioOnly
        self.startSeconds = startSeconds
        self.subtitles = subtitles
        self.resumePositionSeconds = resumePositionSeconds
        self.durationSeconds = durationSeconds
    }
}

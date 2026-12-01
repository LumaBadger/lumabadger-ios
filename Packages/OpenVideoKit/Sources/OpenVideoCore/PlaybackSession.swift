import Foundation

public enum PlaybackMode: String, Codable, Sendable {
    case direct
    case hls
}

public struct SubtitleTrack: Identifiable, Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case embedded
        case sidecar
    }

    public var id: String
    public var label: String
    public var language: String?
    public var url: URL
    public var kind: Kind?
    public var codec: String?

    public init(
        id: String,
        label: String,
        language: String? = nil,
        url: URL,
        kind: Kind? = nil,
        codec: String? = nil
    ) {
        self.id = id
        self.label = label
        self.language = language
        self.url = url
        self.kind = kind
        self.codec = codec
    }
}

/// The server's answer to a playback negotiation request.
public struct PlaybackSession: Codable, Hashable, Sendable {
    public var mediaID: String
    public var mode: PlaybackMode
    public var url: URL
    public var sessionID: String?
    public var videoEncoder: String?
    public var subtitles: [SubtitleTrack]
    public var resumePositionSeconds: Double?
    public var durationSeconds: Double?

    public init(
        mediaID: String,
        mode: PlaybackMode,
        url: URL,
        sessionID: String? = nil,
        videoEncoder: String? = nil,
        subtitles: [SubtitleTrack] = [],
        resumePositionSeconds: Double? = nil,
        durationSeconds: Double? = nil
    ) {
        self.mediaID = mediaID
        self.mode = mode
        self.url = url
        self.sessionID = sessionID
        self.videoEncoder = videoEncoder
        self.subtitles = subtitles
        self.resumePositionSeconds = resumePositionSeconds
        self.durationSeconds = durationSeconds
    }
}

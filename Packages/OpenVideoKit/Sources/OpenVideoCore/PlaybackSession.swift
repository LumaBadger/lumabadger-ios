import Foundation

public enum PlaybackMode: String, Codable, Sendable {
    case direct
    case hls
}

public struct SubtitleTrack: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var label: String
    public var language: String?
    public var url: URL

    public init(id: String, label: String, language: String? = nil, url: URL) {
        self.id = id
        self.label = label
        self.language = language
        self.url = url
    }
}

/// The server's answer to a playback negotiation request.
public struct PlaybackSession: Codable, Hashable, Sendable {
    public var mediaID: String
    public var mode: PlaybackMode
    public var url: URL
    public var subtitles: [SubtitleTrack]
    public var resumePositionSeconds: Double?
    public var durationSeconds: Double?

    private enum CodingKeys: String, CodingKey {
        case mediaID = "mediaId"
        case mode
        case url
        case subtitles
        case resumePositionSeconds
        case durationSeconds
    }

    public init(
        mediaID: String,
        mode: PlaybackMode,
        url: URL,
        subtitles: [SubtitleTrack] = [],
        resumePositionSeconds: Double? = nil,
        durationSeconds: Double? = nil
    ) {
        self.mediaID = mediaID
        self.mode = mode
        self.url = url
        self.subtitles = subtitles
        self.resumePositionSeconds = resumePositionSeconds
        self.durationSeconds = durationSeconds
    }
}

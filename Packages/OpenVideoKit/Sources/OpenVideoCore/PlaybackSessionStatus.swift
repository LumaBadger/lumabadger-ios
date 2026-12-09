import Foundation

/// The server's transcode progress report for an HLS playback session
/// (`GET /api/v1/playback/{session_id}`). Polling this endpoint keeps the
/// session alive, so the client polls it while waiting for a resume point.
public struct PlaybackSessionStatus: Codable, Hashable, Sendable {
    public enum State: String, Codable, Sendable {
        /// No playable segment has been produced yet.
        case starting
        /// At least one segment has been produced.
        case transcoding
        /// The media playlist ended with `#EXT-X-ENDLIST`.
        case completed
        /// The encoder failed or the playlist is incomplete.
        case failed
    }

    public var sessionID: String
    public var state: State
    /// The requested source offset echoed back when the session was created.
    public var startSeconds: Double
    /// Sum of produced segment durations, relative to `start_seconds` — not
    /// the full media duration.
    public var producedSeconds: Double
    /// HLS target segment duration, or nil before a playlist exists.
    public var targetDuration: Int?
    /// True when the media playlist contains `#EXT-X-ENDLIST`.
    public var endlist: Bool
    /// Idle timeout remaining before this request refreshed it.
    public var expiresInSeconds: Double
    public var error: String?

    private enum CodingKeys: String, CodingKey {
        case sessionID = "sessionId"
        case state
        case startSeconds
        case producedSeconds
        case targetDuration
        case endlist
        case expiresInSeconds
        case error
    }

    public init(
        sessionID: String,
        state: State,
        startSeconds: Double,
        producedSeconds: Double,
        targetDuration: Int?,
        endlist: Bool,
        expiresInSeconds: Double,
        error: String? = nil
    ) {
        self.sessionID = sessionID
        self.state = state
        self.startSeconds = startSeconds
        self.producedSeconds = producedSeconds
        self.targetDuration = targetDuration
        self.endlist = endlist
        self.expiresInSeconds = expiresInSeconds
        self.error = error
    }
}

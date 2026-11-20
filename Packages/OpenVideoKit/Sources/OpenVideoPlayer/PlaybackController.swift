import AVFoundation
import Foundation
import Observation
import OpenVideoCore
import OpenVideoNetwork

/// Drives AVPlayer playback for one media item, including resume decisions
/// and periodic history heartbeats.
@MainActor
@Observable
public final class PlaybackController {
    public enum Status: Equatable, Sendable {
        case idle
        case loading
        case ready
        case failed(String)
    }

    public let mediaID: String
    public let title: String
    public let player = AVPlayer()

    public private(set) var status: Status = .idle
    public private(set) var currentTime: Double = 0
    public private(set) var duration: Double = 0
    public private(set) var isPlaying = false
    public private(set) var isBuffering = false
    public private(set) var subtitles: [SubtitleTrack] = []
    public private(set) var suggestedStart: Double?
    public private(set) var hasEnded = false
    public var gravity: AVLayerVideoGravity = .resizeAspect

    private let client: OpenVideoAPIClient
    private let quality: String?
    private var session: PlaybackSession?
    private var ticker: Task<Void, Never>?
    private var lastHeartbeatPosition: Double = -1
    private var didStart = false

    public init(mediaID: String, title: String, client: OpenVideoAPIClient, quality: String? = nil) {
        self.mediaID = mediaID
        self.title = title
        self.client = client
        self.quality = quality
        player.allowsExternalPlayback = true
        player.preventsDisplaySleepDuringVideoPlayback = true
    }

    // MARK: - Loading

    public func prepare() async {
        guard status == .idle else { return }
        status = .loading
        do {
            let session = try await client.createPlaybackSession(mediaID: mediaID, quality: quality)
            self.session = session
            self.duration = session.durationSeconds ?? 0
            self.subtitles = session.subtitles

            if let resume = session.resumePositionSeconds, resume > 0 {
                let decision = ResumePolicy.decision(
                    position: resume,
                    duration: session.durationSeconds
                )
                if case let .resume(at) = decision {
                    suggestedStart = at
                    currentTime = at
                }
            }

            let asset = makeAsset(for: session.url)
            let item = AVPlayerItem(asset: asset)
            player.replaceCurrentItem(with: item)
            status = .ready
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    // MARK: - Transport

    public func start(from seconds: Double = 0) {
        guard status == .ready else { return }
        didStart = true
        hasEnded = false
        lastHeartbeatPosition = seconds
        currentTime = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        player.play()
        isPlaying = true
        startTicker()
    }

    public func play() {
        guard status == .ready else { return }
        if !didStart {
            start(from: suggestedStart ?? 0)
            return
        }
        player.play()
        isPlaying = true
        startTicker()
    }

    public func pause() {
        player.pause()
        isPlaying = false
        updateCurrentTime()
        sendHeartbeat()
    }

    public func togglePlayPause() {
        isPlaying ? pause() : play()
    }

    public func seek(to seconds: Double) {
        let upperBound = duration > 0 ? duration : seconds
        currentTime = max(0, min(seconds, upperBound))
        player.seek(to: CMTime(seconds: currentTime, preferredTimescale: 600))
    }

    public func skip(by seconds: Double) {
        seek(to: currentTime + seconds)
    }

    /// Flushes the final progress update and tears down timers. Call from the
    /// view's `onDisappear`.
    public func finish() {
        guard didStart else { return }
        updateCurrentTime()
        pause()
        ticker?.cancel()
        ticker = nil
        player.replaceCurrentItem(with: nil)
    }

    // MARK: - Heartbeat

    private func startTicker() {
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self else { return }
                self.tick()
            }
        }
    }

    private func tick() {
        guard status == .ready else { return }
        updateCurrentTime()
        isPlaying = player.timeControlStatus == .playing
        isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate

        if duration <= 0, let itemDuration = player.currentItem?.duration.seconds,
           itemDuration.isFinite, itemDuration > 0 {
            duration = itemDuration
        }

        if !hasEnded, duration > 0, currentTime >= duration - 0.5, !isPlaying {
            hasEnded = true
            currentTime = duration
            sendHeartbeat()
        } else if isPlaying, currentTime - lastHeartbeatPosition >= 15 {
            sendHeartbeat()
        }
    }

    private func updateCurrentTime() {
        let seconds = player.currentTime().seconds
        if seconds.isFinite {
            currentTime = max(0, seconds)
        }
    }

    private func sendHeartbeat() {
        guard didStart, duration > 0 else { return }
        let position = min(currentTime, duration)
        lastHeartbeatPosition = position
        let api = client
        let mediaID = mediaID
        Task {
            try? await api.updateHistory(mediaID: mediaID, position: position, duration: duration)
        }
    }

    private func makeAsset(for url: URL) -> AVURLAsset {
        guard let token = client.configuration.token, !token.isEmpty else {
            return AVURLAsset(url: url)
        }
        return AVURLAsset(
            url: url,
            options: ["AVURLAssetHTTPHeaderFieldsKey": ["Authorization": "Bearer \(token)"]]
        )
    }
}

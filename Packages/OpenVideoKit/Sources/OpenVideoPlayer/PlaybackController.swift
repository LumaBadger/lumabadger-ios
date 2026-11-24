import AVFoundation
import Foundation
import Observation
import OpenVideoCore
import OpenVideoNetwork

/// Drives AVPlayer playback for one media item, including resume decisions,
/// subtitle overlays, now-playing metadata, and history heartbeats.
@MainActor
@Observable
public final class PlaybackController {
    public enum Status: Equatable, Sendable {
        case idle
        case loading
        case ready
        case failed(String)
    }

    public private(set) var mediaID: String
    public let title: String
    public let isAudio: Bool
    public let player = AVPlayer()

    public private(set) var status: Status = .idle
    public private(set) var currentTime: Double = 0
    public private(set) var duration: Double = 0
    public private(set) var isPlaying = false
    public private(set) var isBuffering = false
    public private(set) var videoAspectRatio: Double?
    public private(set) var subtitles: [SubtitleTrack] = []
    public private(set) var selectedSubtitleID: String?
    public private(set) var cues: [SubtitleCue] = []
    public private(set) var subtitleError: String?
    public private(set) var audioTracks: [MediaAudioTrack] = []
    public private(set) var selectedAudioTrackID: String?
    public private(set) var suggestedStart: Double?
    public private(set) var hasEnded = false
    public var gravity: AVLayerVideoGravity = .resizeAspect

    public var activeSubtitleText: String? {
        cues.last { $0.contains(currentTime) }?.text
    }

    private let client: OpenVideoAPIClient?
    private let quality: String?
    private let localURL: URL?
    private let staleMediaResolver: (@MainActor () async -> String?)?
    private let subtitleLoader = SubtitleLoader()
    private let nowPlaying = NowPlayingController()
    private var audioGroup: AVMediaSelectionGroup?
    private var session: PlaybackSession?
    private var ticker: Task<Void, Never>?
    private var lastHeartbeatPosition: Double = -1
    private var lastNowPlayingUpdate: Double = -100
    private var didStart = false
    private var remoteConfigured = false
    private var wasPlayingBeforeInterruption = false
    private var startGeneration = 0

    public init(
        mediaID: String,
        title: String,
        client: OpenVideoAPIClient? = nil,
        quality: String? = nil,
        isAudio: Bool = false,
        localURL: URL? = nil,
        staleMediaResolver: (@MainActor () async -> String?)? = nil
    ) {
        self.mediaID = mediaID
        self.title = title
        self.client = client
        self.quality = quality
        self.isAudio = isAudio
        self.localURL = localURL
        self.staleMediaResolver = staleMediaResolver
        player.allowsExternalPlayback = true
        player.preventsDisplaySleepDuringVideoPlayback = true
        if isAudio {
            nowPlaying.configureAudioSession()
        }
    }

    // MARK: - Loading

    public func prepare() async {
        guard status == .idle else { return }
        status = .loading
        configureRemoteCommandsIfNeeded()

        if let localURL {
            let asset = AVURLAsset(url: localURL)
            player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
            if let loaded = try? await asset.load(.duration) {
                let seconds = loaded.seconds
                if seconds.isFinite, seconds > 0 {
                    duration = seconds
                }
            }
            await loadAudioTracks()
            status = .ready
            return
        }

        guard let client else {
            status = .failed("Not connected to a server.")
            return
        }

        do {
            try await loadRemoteSession(using: client, allowStaleRetry: true)
            status = .ready
        } catch let error as APIError where error.isUnsupportedMedia {
            status = .failed(
                "This file uses a container or codec the server cannot prepare for this device. "
                    + "Ask the server owner to enable transcoding for \(title)."
            )
        } catch let error as APIError
            where isAudio && (error.statusCode ?? 0) >= 400 && (error.statusCode ?? 0) < 500 {
            status = .failed(
                "This audio format is not supported. Ask the server owner to enable "
                    + "an AVFoundation-compatible audio stream."
            )
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private func loadRemoteSession(using client: OpenVideoAPIClient, allowStaleRetry: Bool) async throws {
        let details: MediaDetails?
        do {
            details = try await client.mediaDetails(mediaID: mediaID)
        } catch let error as APIError where error.isNotFound && allowStaleRetry {
            details = nil
        }

        let session: PlaybackSession
        do {
            session = try await client.createPlaybackSession(mediaID: mediaID, quality: quality)
        } catch let error as APIError where error.isNotFound && allowStaleRetry {
            guard let freshID = await staleMediaResolver?(), freshID != mediaID else {
                throw error
            }
            mediaID = freshID
            return try await loadRemoteSession(using: client, allowStaleRetry: false)
        }

        self.session = session
        duration = session.durationSeconds ?? details?.durationSeconds ?? 0
        videoAspectRatio = details?.displayAspectRatio
        subtitles = session.subtitles.isEmpty
            ? fallbackSubtitles(from: details)
            : session.subtitles

        var resume = session.resumePositionSeconds
        if resume == nil,
           let history = try? await client.history(),
           let entry = history.first(where: { $0.mediaID == mediaID }) {
            resume = entry.positionSeconds
        }
        if let resume, resume > 0 {
            let decision = ResumePolicy.decision(
                position: resume,
                duration: session.durationSeconds ?? details?.durationSeconds
            )
            if case let .resume(at) = decision {
                suggestedStart = at
                currentTime = at
            }
        }

        let asset = makeAsset(for: session.url)
        player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
        await loadAudioTracks()
    }

    private func fallbackSubtitles(from details: MediaDetails?) -> [SubtitleTrack] {
        guard let details, let client else { return [] }
        return details.subtitleStreams.compactMap { stream in
            guard let url = client.subtitleURL(mediaID: mediaID, trackID: String(stream.index)) else {
                return nil
            }
            let label = stream.title ?? stream.language ?? "Subtitle \(stream.index)"
            return SubtitleTrack(
                id: "stream-\(stream.index)",
                label: label,
                language: stream.language,
                url: url
            )
        }
    }

    // MARK: - Transport

    public func start(from seconds: Double = 0) {
        guard status == .ready else { return }
        startGeneration += 1
        let generation = startGeneration
        didStart = true
        hasEnded = false
        lastHeartbeatPosition = seconds
        currentTime = seconds
        isPlaying = true
        let target = CMTime(seconds: seconds, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            guard finished else { return }
            Task { @MainActor [weak self] in
                guard let self, self.didStart, self.startGeneration == generation else { return }
                self.player.play()
            }
        }
        nowPlaying.activate(
            title: title,
            duration: duration,
            position: seconds,
            isPlaying: true,
            isAudio: isAudio
        )
        startTicker()
    }

    public func play() {
        guard status == .ready else { return }
        if !didStart {
            start(from: 0)
            return
        }
        player.play()
        isPlaying = true
        nowPlaying.update(position: currentTime, duration: duration, isPlaying: true)
        startTicker()
    }

    public func pause() {
        startGeneration += 1
        player.pause()
        isPlaying = false
        updateCurrentTime()
        sendHeartbeat()
        nowPlaying.update(position: currentTime, duration: duration, isPlaying: false)
    }

    public func togglePlayPause() {
        isPlaying ? pause() : play()
    }

    public func seek(to seconds: Double) {
        guard status == .ready else { return }
        let upperBound = duration > 0 ? duration : seconds
        currentTime = max(0, min(seconds, upperBound))
        player.seek(to: CMTime(seconds: currentTime, preferredTimescale: 600))
        nowPlaying.update(position: currentTime, duration: duration, isPlaying: isPlaying)
    }

    public func skip(by seconds: Double) {
        seek(to: currentTime + seconds)
    }

    /// Picture in Picture requires an active playback audio session.
    public func prepareForPictureInPicture() {
        nowPlaying.configureAudioSession()
    }

    /// Flushes the final progress update and tears down timers. Call from the
    /// view's `onDisappear`.
    public func finish() {
        if didStart {
            updateCurrentTime()
            pause()
        }
        ticker?.cancel()
        ticker = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        nowPlaying.deactivate()

        if let sessionID = session?.sessionID, let api = client {
            Task {
                try? await api.endPlaybackSession(sessionID: sessionID)
            }
        }
        session = nil
        didStart = false
    }

    // MARK: - Subtitles

    public func selectSubtitle(_ id: String?) async {
        subtitleError = nil
        guard let id else {
            selectedSubtitleID = nil
            cues = []
            return
        }
        guard let track = subtitles.first(where: { $0.id == id }) else { return }
        selectedSubtitleID = id
        do {
            let loaded = try await subtitleLoader.cues(
                for: resolvedURL(track.url),
                token: client?.configuration.token
            )
            guard selectedSubtitleID == id else { return }
            cues = loaded
        } catch {
            guard selectedSubtitleID == id else { return }
            cues = []
            subtitleError = error.localizedDescription
        }
    }

    // MARK: - Audio Tracks

    public func selectAudioTrack(_ id: String?) {
        guard let group = audioGroup, let item = player.currentItem else { return }

        if let id,
           let index = audioTracks.firstIndex(where: { $0.id == id }),
           group.options.indices.contains(index) {
            item.select(group.options[index], in: group)
            selectedAudioTrackID = id
        } else if let fallback = group.defaultOption {
            item.select(fallback, in: group)
            selectedAudioTrackID = nil
        }
    }

    private func loadAudioTracks() async {
        guard let item = player.currentItem else { return }
        do {
            guard let group = try await item.asset.loadMediaSelectionGroup(for: .audible) else {
                audioTracks = []
                return
            }
            audioGroup = group
            let selected = item.currentMediaSelection.selectedMediaOption(in: group)
            audioTracks = group.options.enumerated().map { index, option in
                MediaAudioTrack(id: "audio-\(index)", title: option.displayName)
            }
            if let selected,
               let index = group.options.firstIndex(where: { $0.isEqual(selected) }) {
                selectedAudioTrackID = "audio-\(index)"
            } else {
                selectedAudioTrackID = nil
            }
        } catch {
            audioTracks = []
            selectedAudioTrackID = nil
        }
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

        if let size = player.currentItem?.presentationSize, size.width > 0, size.height > 0 {
            videoAspectRatio = Double(size.width / size.height)
        }
        if duration <= 0, let itemDuration = player.currentItem?.duration.seconds,
           itemDuration.isFinite, itemDuration > 0 {
            duration = itemDuration
        }

        if isPlaying, abs(currentTime - lastNowPlayingUpdate) >= 5 {
            lastNowPlayingUpdate = currentTime
            nowPlaying.update(position: currentTime, duration: duration, isPlaying: true)
        }

        if !hasEnded, duration > 0, currentTime >= duration - 0.5, !isPlaying {
            hasEnded = true
            currentTime = duration
            sendHeartbeat()
            nowPlaying.update(position: duration, duration: duration, isPlaying: false)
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
        guard didStart, duration > 0, let api = client else { return }
        let position = min(currentTime, duration)
        lastHeartbeatPosition = position
        let mediaID = mediaID
        Task {
            try? await api.updateHistory(mediaID: mediaID, position: position, duration: duration)
        }
    }

    // MARK: - Helpers

    private func configureRemoteCommandsIfNeeded() {
        guard !remoteConfigured else { return }
        remoteConfigured = true
        nowPlaying.onPlay = { [weak self] in self?.play() }
        nowPlaying.onPause = { [weak self] in self?.pause() }
        nowPlaying.onToggle = { [weak self] in self?.togglePlayPause() }
        nowPlaying.onSkipForward = { [weak self] in self?.skip(by: 15) }
        nowPlaying.onSkipBackward = { [weak self] in self?.skip(by: -15) }
        nowPlaying.onSeek = { [weak self] position in self?.seek(to: position) }
        nowPlaying.onInterruption = { [weak self] phase in self?.handleAudioInterruption(phase) }
        nowPlaying.onRouteChange = { [weak self] reason in self?.handleAudioRouteChange(reason) }
    }

    private func handleAudioInterruption(_ phase: AudioInterruptionPhase) {
        switch phase {
        case .began:
            guard AudioSessionPolicy.response(to: phase, wasPlaying: isPlaying) == .pause else {
                return
            }
            wasPlayingBeforeInterruption = true
            pause()
        case let .ended(shouldResume):
            let response = AudioSessionPolicy.response(
                to: .ended(shouldResume: shouldResume),
                wasPlaying: wasPlayingBeforeInterruption
            )
            wasPlayingBeforeInterruption = false
            guard response == .resume, status == .ready else { return }
            nowPlaying.configureAudioSession()
            play()
        }
    }

    private func handleAudioRouteChange(_ reason: AudioRouteChangeReason) {
        guard AudioSessionPolicy.response(to: reason, wasPlaying: isPlaying) == .pause else {
            return
        }
        pause()
    }

    private func resolvedURL(_ url: URL) -> URL {
        guard url.scheme == nil, let client else { return url }
        return URL(string: url.relativeString, relativeTo: client.baseURL)?.absoluteURL ?? url
    }

    private func makeAsset(for url: URL) -> AVURLAsset {
        guard let token = client?.configuration.token, !token.isEmpty else {
            return AVURLAsset(url: url)
        }
        return AVURLAsset(
            url: url,
            options: ["AVURLAssetHTTPHeaderFieldsKey": ["Authorization": "Bearer \(token)"]]
        )
    }
}

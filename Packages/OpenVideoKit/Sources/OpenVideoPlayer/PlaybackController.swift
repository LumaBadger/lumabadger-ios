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

    /// Progress reported while the player is detached and polling the server
    /// for the segments needed to resume at `targetSeconds`.
    public struct ResumePreparation: Equatable, Sendable {
        public enum Phase: Equatable, Sendable {
            case waitingForServer
            case attaching
        }

        public var targetSeconds: Double
        /// Server-produced duration relative to `startSeconds`.
        public var producedSeconds: Double
        /// Session source offset echoed by the server.
        public var startSeconds: Double = 0
        public var phase: Phase

        /// Fraction of the resume target the server has produced, clamped 0...1.
        public var progress: Double {
            guard targetSeconds > 0 else { return phase == .attaching ? 1 : 0 }
            return min(max((startSeconds + producedSeconds) / targetSeconds, 0), 1)
        }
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
    /// Natural dimensions of the video currently presented by AVPlayer.
    public private(set) var videoSize: CGSize?
    public private(set) var subtitles: [SubtitleTrack] = []
    public private(set) var selectedSubtitleID: String?
    public private(set) var cues: [SubtitleCue] = []
    public private(set) var subtitleError: String?
    public private(set) var suggestedStart: Double?
    public private(set) var hasEnded = false
    public private(set) var seekableTimeRange: ClosedRange<Double>?
    public private(set) var bufferedTimeRange: ClosedRange<Double>?
    public var gravity: AVLayerVideoGravity = .resizeAspect

    /// Set while a detached HLS session is being prepared up to a resume point.
    public private(set) var resumePreparation: ResumePreparation?
    /// Explains why a detached resume wait ended without reaching the target.
    public private(set) var resumeWaitMessage: String?
    /// Hard upper bound on how long to wait for the server to produce a resume
    /// point before handing control back to the user.
    public var resumeWaitDeadline: TimeInterval = 600

    /// The portion of the program that AVFoundation can currently seek to.
    /// During an in-progress HLS session this tracks the segments advertised
    /// by the event playlist and expands as more segments are produced.
    public var scrubbableRange: ClosedRange<Double> {
        if seekableTimeRange == nil, session?.mode == .hls, !hasEnded {
            let upper = max(0, min(currentTime, duration > 0 ? duration : currentTime))
            return 0...upper
        }
        return Self.scrubbableRange(seekable: seekableTimeRange, duration: duration)
    }

    /// True when the program duration extends beyond the seekable range.
    public var isSeekingLimited: Bool {
        guard duration.isFinite, duration > 0 else { return false }
        return scrubbableRange.upperBound + 0.5 < duration
    }

    public var activeSubtitleText: String? {
        cues.last { $0.contains(currentTime) }?.text
    }

    /// Playback mode negotiated with the server, or nil for local files.
    public var playbackMode: PlaybackMode? {
        session?.mode
    }

    /// True when the media is played from a local file rather than the server.
    public var isLocalPlayback: Bool {
        localURL != nil
    }

    /// True when a subtitle track is selected and captions should be drawn.
    public var isSubtitlesEnabled: Bool {
        selectedSubtitleID != nil
    }

    private let client: OpenVideoAPIClient?
    private let quality: String?
    private let localURL: URL?
    private let staleMediaResolver: (@MainActor () async -> String?)?
    private let subtitleLoader = SubtitleLoader()
    private var preferredSubtitleID: String?
    private let nowPlaying = NowPlayingController()
    private var session: PlaybackSession?
    private var ticker: Task<Void, Never>?
    private var lastHeartbeatPosition: Double = -1
    private var lastNowPlayingUpdate: Double = -100
    private var didStart = false
    private var remoteConfigured = false
    private var wasPlayingBeforeInterruption = false
    private var startGeneration = 0
    private var itemGeneration = 0
    private var itemObservers: [NSKeyValueObservation] = []
    private var notificationObservers: [NSObjectProtocol] = []
    private var stallTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var targetDurationTask: Task<Void, Never>?
    private var keepaliveTask: Task<Void, Never>?
    private var hlsTargetDurationSeconds: Double?
    private var isReusingSession = false
    private var resumeGeneration = 0
    private var stallExtensionCount = 0
    private var lastStallProducedSeconds: Double = 0
    private var pausedForKeepalive = false

    private static let defaultStallWatchdogSeconds = 30.0
    private static let resumeAttachTimeoutSeconds = 30.0
    private static let resumeMaxTransientFailures = 4
    private static let sessionCreateRateLimitRetries = 3
    /// Upper bound for the encoder failure detail (summary plus ffmpeg stderr
    /// tail) shown in the failure screen.
    static let maxEncoderFailureDetailCharacters = 4_000

    static func stallWatchdogSeconds(for targetDuration: Double?) -> Double {
        guard let targetDuration, targetDuration.isFinite, targetDuration > 0 else {
            return defaultStallWatchdogSeconds
        }
        return max(defaultStallWatchdogSeconds, targetDuration * 2)
    }

    /// Strategy A seeks immediately; strategy B waits for the server when the
    /// resume target lies beyond what AVFoundation can currently seek to.
    static func shouldWaitForServer(
        target: Double,
        seekable: ClosedRange<Double>?,
        mode: PlaybackMode?
    ) -> Bool {
        guard mode == .hls else { return false }
        guard let seekable,
              seekable.lowerBound.isFinite,
              seekable.upperBound.isFinite else {
            return true
        }
        return seekable.upperBound + 0.5 < target
    }

    static func serverProducedSatisfied(startSeconds: Double, produced: Double, target: Double) -> Bool {
        let producedThrough = startSeconds + produced
        return startSeconds.isFinite
            && produced.isFinite
            && producedThrough + 0.5 >= target
    }

    static func resumePollInterval(targetDuration: Int?) -> Double {
        let seconds = Double(targetDuration ?? 2)
        return min(max(seconds, 1), 6)
    }

    static func keepalivePollInterval(expiresInSeconds: Double) -> Double {
        guard expiresInSeconds.isFinite, expiresInSeconds > 0 else { return 5 }
        return min(max(expiresInSeconds / 2, 1), 30)
    }

    static func shouldExtendStall(
        producedSeconds: Double,
        lastProducedSeconds: Double,
        extensions: Int
    ) -> Bool {
        guard extensions < 2,
              producedSeconds.isFinite,
              lastProducedSeconds.isFinite else {
            return false
        }
        return producedSeconds > lastProducedSeconds + 0.01
    }

    static func resolveResumeTarget(_ request: Double, duration: Double) -> Double {
        guard request.isFinite else { return 0 }
        let upper = duration.isFinite && duration > 0 ? duration : max(request, 0)
        return max(0, min(request, upper))
    }

    static func scrubbableRange(
        seekable: ClosedRange<Double>?,
        duration: Double
    ) -> ClosedRange<Double> {
        let fallbackEnd = duration.isFinite && duration > 0 ? duration : 1
        guard let seekable,
              seekable.lowerBound.isFinite,
              seekable.upperBound.isFinite else {
            return 0...fallbackEnd
        }
        let lower = max(0, seekable.lowerBound)
        var upper = max(lower, seekable.upperBound)
        if duration.isFinite, duration > 0 {
            upper = min(upper, duration)
        }
        guard upper > lower else { return 0...fallbackEnd }
        return lower...upper
    }

    static func clampedSeekTime(
        _ seconds: Double,
        duration: Double,
        seekableRange: ClosedRange<Double>?
    ) -> Double {
        guard seconds.isFinite else { return 0 }
        let fallbackEnd = duration.isFinite && duration > 0 ? duration : max(seconds, 0)
        var lower = 0.0
        var upper = max(0, fallbackEnd)
        if let seekableRange,
           seekableRange.lowerBound.isFinite,
           seekableRange.upperBound.isFinite {
            lower = max(0, seekableRange.lowerBound)
            upper = min(upper, seekableRange.upperBound)
        }
        if upper < lower { upper = lower }
        return max(lower, min(seconds, upper))
    }

    static func mergedTimeRange(from timeRanges: [CMTimeRange]) -> ClosedRange<Double>? {
        let ranges = timeRanges.compactMap { range -> ClosedRange<Double>? in
            guard range.isValid else { return nil }
            let start = range.start.seconds
            let end = CMTimeRangeGetEnd(range).seconds
            guard start.isFinite, end.isFinite, start >= 0, end > start else { return nil }
            return start...end
        }.sorted { $0.lowerBound < $1.lowerBound }

        guard var merged = ranges.first else { return nil }
        for range in ranges.dropFirst() where range.lowerBound <= merged.upperBound + 0.5 {
            merged = merged.lowerBound...max(merged.upperBound, range.upperBound)
        }
        return merged
    }

    /// AVFoundation briefly reports empty time-range arrays while it refreshes
    /// an HLS playlist. Keep the previous non-empty snapshot instead of
    /// collapsing the scrubber bands, then adopt the next real snapshot.
    static func resolvedTimeRange(
        from timeRanges: [CMTimeRange],
        previous: ClosedRange<Double>?
    ) -> ClosedRange<Double>? {
        mergedTimeRange(from: timeRanges) ?? previous
    }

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
    }

    // MARK: - Loading

    public func prepare() async {
        guard status == .idle else { return }
        status = .loading
        configureRemoteCommandsIfNeeded()

        if let localURL {
            let asset = AVURLAsset(url: localURL)
            let item = AVPlayerItem(asset: asset)
            player.replaceCurrentItem(with: item)
            observe(item)
            if let loaded = try? await asset.load(.duration) {
                let seconds = loaded.seconds
                if seconds.isFinite, seconds > 0 {
                    duration = seconds
                }
            }
            if case .failed = status { return }
            status = .ready
            return
        }

        guard let client else {
            status = .failed("Not connected to a server.")
            return
        }

        do {
            try await loadRemoteSession(using: client, allowStaleRetry: true)
            if case .failed = status { return }
            status = .ready
        } catch let error as APIError where error.isUnsupportedMedia {
            status = .failed(
                "This file uses a container or codec the server cannot prepare for this device. "
                    + "Ask the server owner to enable transcoding for \(title)."
            )
        } catch let error as APIError
            where isAudio
                && error.statusCode != 401
                && error.statusCode != 403
                && (error.statusCode ?? 0) >= 400 && (error.statusCode ?? 0) < 500 {
            status = .failed(
                "This audio format is not supported. Ask the server owner to enable "
                    + "an AVFoundation-compatible audio stream."
            )
        } catch let error as APIError {
            status = .failed(Self.playbackFailureMessage(for: error))
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private func loadRemoteSession(using client: OpenVideoAPIClient, allowStaleRetry: Bool) async throws {
        async let detailsValue: MediaDetails? = try? await client.mediaDetails(mediaID: mediaID)
        async let historyValue: [HistoryEntry]? = try? await client.history()

        let session: PlaybackSession
        var rateLimitAttempts = 0
        while true {
            do {
                session = try await client.createPlaybackSession(mediaID: mediaID, quality: quality)
                break
            } catch let error as APIError where error.isNotFound && allowStaleRetry {
                guard let freshID = await staleMediaResolver?(), freshID != mediaID else {
                    throw error
                }
                mediaID = freshID
                return try await loadRemoteSession(using: client, allowStaleRetry: false)
            } catch let error as APIError
                where error.statusCode == 429
                    && rateLimitAttempts < Self.sessionCreateRateLimitRetries {
                rateLimitAttempts += 1
                let delay = error.retryAfter
                    ?? pow(2, Double(rateLimitAttempts - 1))
                try? await Task.sleep(for: .seconds(delay))
                continue
            }
        }

        let details = await detailsValue
        self.session = session
        resetTargetDuration()
        duration = session.durationSeconds ?? details?.durationSeconds ?? 0
        videoAspectRatio = details?.displayAspectRatio
        subtitles = session.subtitles.isEmpty
            ? fallbackSubtitles(from: details)
            : session.subtitles

        if session.mode == .hls,
           let sessionID = session.sessionID {
            do {
                let initialStatus = try await client.playbackSessionStatus(sessionID: sessionID)
                if initialStatus.state == .failed {
                    discardFailedSession()
                    status = .failed(
                        Self.encoderFailureDetail(initialStatus.error)
                            ?? "The server could not prepare this stream."
                    )
                    return
                }
                if let targetDuration = initialStatus.targetDuration {
                    hlsTargetDurationSeconds = Double(targetDuration)
                }
            } catch let error as APIError where error.statusCode == 502 {
                status = .failed(Self.playbackFailureMessage(for: error))
                return
            } catch {
                // Status is advisory during preparation; item loading surfaces other failures.
            }
        }

        var resume = session.resumePositionSeconds
        if resume == 0,
           let history = await historyValue,
           let entry = history.first(where: { $0.mediaID == mediaID }) {
            resume = entry.positionSeconds
        }
        if resume > 0 {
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
        let item = AVPlayerItem(asset: asset)
        player.replaceCurrentItem(with: item)
        observe(item)
    }

    private func refreshTargetDurationIfNeeded() {
        guard hlsTargetDurationSeconds == nil,
              targetDurationTask == nil,
              let client,
              let session,
              session.mode == .hls else {
            return
        }
        let url = session.url
        let sessionID = session.sessionID
        targetDurationTask = Task { [weak self] in
            var duration: Double?
            if let sessionID,
               let status = try? await client.playbackSessionStatus(sessionID: sessionID),
               let targetDuration = status.targetDuration {
                duration = Double(targetDuration)
            }
            if duration == nil {
                duration = await client.hlsTargetDuration(for: url)
            }
            guard !Task.isCancelled, let self else { return }
            guard self.session?.sessionID == sessionID, self.session?.url == url else { return }
            self.targetDurationTask = nil
            self.hlsTargetDurationSeconds = duration
            if duration != nil, self.stallTask != nil {
                self.handleStall()
            }
        }
    }

    private func resetTargetDuration() {
        targetDurationTask?.cancel()
        targetDurationTask = nil
        hlsTargetDurationSeconds = nil
    }

    /// Reattaches to the live session when possible so a retry resumes at the
    /// last position without restarting the server-side transcode. Falls back
    /// to a fresh session when the existing playlist is gone.
    public func retry() async {
        guard case .failed = status else { return }
        let resume = currentTime
        if let session {
            isReusingSession = true
            teardownItem()
            stallTask?.cancel()
            stallTask = nil
            status = .idle
            hasEnded = false
            isBuffering = false
            suggestedStart = nil
            let item = AVPlayerItem(asset: makeAsset(for: session.url))
            player.replaceCurrentItem(with: item)
            observe(item)
            status = .ready
            await beginResume(to: resume)
            return
        }
        await rebuildSession(resumingAt: resume)
    }

    private func rebuildSession(resumingAt resume: Double) async {
        isReusingSession = false
        pausedForKeepalive = false
        stopSessionKeepalive()
        let previousSession = session
        resetTargetDuration()
        teardownItem()
        session = nil
        status = .idle
        hasEnded = false
        isBuffering = false
        if let sessionID = previousSession?.sessionID, let api = client {
            Task {
                try? await api.endPlaybackSession(sessionID: sessionID)
            }
        }
        await prepare()
        if status == .ready, resume > 0 {
            await beginResume(to: resume, allowRebuild: false)
        }
    }

    // MARK: - Resume preparation

    /// Resumes from the item's suggested start using strategy A (seek when the
    /// target is already seekable) or B (detach and wait for the server).
    public func resumePlayback() async {
        let target = suggestedStart ?? 0
        await beginResume(to: target)
    }

    /// Cancels a pending detached wait, keeping the item paused at the start so
    /// the user can start over or try again.
    public func cancelResumePreparation() {
        guard resumePreparation != nil else { return }
        resumeGeneration += 1
        resumePreparation = nil
        resumeWaitMessage = nil
        reattachFreshItemAtStart()
    }

    private func beginResume(to request: Double, allowRebuild: Bool = true) async {
        resumeWaitMessage = nil
        let target = Self.resolveResumeTarget(request, duration: duration)
        if Self.shouldWaitForServer(
            target: target,
            seekable: seekableTimeRange,
            mode: session?.mode
        ) {
            await waitForResumePoint(target, allowRebuild: allowRebuild)
        } else {
            start(from: target)
        }
    }

    private func waitForResumePoint(_ target: Double, allowRebuild: Bool) async {
        guard let session,
              session.mode == .hls,
              let sessionID = session.sessionID,
              let client else {
            start(from: target)
            return
        }

        isReusingSession = false
        resumeGeneration += 1
        let generation = resumeGeneration
        resumeWaitMessage = nil
        teardownItem()
        player.pause()
        isPlaying = false
        isBuffering = false
        stallTask?.cancel()
        stallTask = nil
        resumePreparation = ResumePreparation(
            targetSeconds: target,
            producedSeconds: 0,
            phase: .waitingForServer
        )

        let deadline = Date().addingTimeInterval(resumeWaitDeadline)
        var transientFailures = 0
        while !Task.isCancelled, generation == resumeGeneration {
            if Date() >= deadline {
                guard generation == resumeGeneration else { return }
                endResumeWait(
                    message: "Preparing your resume point took too long. "
                        + "Try again or start from the beginning."
                )
                return
            }

            let status: PlaybackSessionStatus
            do {
                status = try await client.playbackSessionStatus(sessionID: sessionID)
            } catch let error as APIError where error.isNotFound {
                guard generation == resumeGeneration else { return }
                resumePreparation = nil
                if allowRebuild {
                    await rebuildSession(resumingAt: target)
                } else {
                    fail("The playback session expired. Try again.")
                }
                return
            } catch let error as APIError {
                guard generation == resumeGeneration else { return }
                if case .transport = error,
                   transientFailures < Self.resumeMaxTransientFailures {
                    transientFailures += 1
                    let backoff = min(pow(2, Double(transientFailures - 1)), 8)
                    try? await Task.sleep(for: .seconds(backoff))
                    continue
                }
                resumePreparation = nil
                fail(Self.playbackFailureMessage(for: error))
                return
            } catch {
                guard generation == resumeGeneration else { return }
                resumePreparation = nil
                fail(error.localizedDescription)
                return
            }
            guard generation == resumeGeneration else { return }

            switch status.state {
            case .failed:
                resumePreparation = nil
                discardFailedSession()
                fail(
                    Self.encoderFailureDetail(status.error)
                        ?? "The server could not prepare this stream."
                )
                return
            case .starting, .transcoding, .completed:
                resumePreparation?.startSeconds = status.startSeconds
                resumePreparation?.producedSeconds = status.producedSeconds
                let satisfied = status.state == .completed
                    || Self.serverProducedSatisfied(
                        startSeconds: status.startSeconds,
                        produced: status.producedSeconds,
                        target: target
                    )
                if satisfied {
                    let finalTarget = status.state == .completed
                        ? Self.resolveResumeTarget(target, duration: duration)
                        : target
                    resumePreparation?.phase = .attaching
                    await attachAndSeek(to: finalTarget, generation: generation)
                    return
                }
            }

            let interval = Self.resumePollInterval(targetDuration: status.targetDuration)
            try? await Task.sleep(for: .seconds(interval))
        }
    }

    private func attachAndSeek(to target: Double, generation: Int) async {
        guard generation == resumeGeneration, let session else { return }
        let item = AVPlayerItem(asset: makeAsset(for: session.url))
        player.replaceCurrentItem(with: item)
        observe(item)

        let deadline = Date().addingTimeInterval(Self.resumeAttachTimeoutSeconds)
        while !Task.isCancelled, generation == resumeGeneration {
            if item.status == .failed {
                resumePreparation = nil
                fail(item.error?.localizedDescription
                    ?? "The media could not be played. Check the server and try again.")
                return
            }
            updateTimeRanges()
            if item.status == .readyToPlay,
               let seekable = seekableTimeRange,
               seekable.upperBound + 0.5 >= target {
                resumePreparation = nil
                start(from: target)
                return
            }
            if Date() >= deadline {
                resumePreparation = nil
                fail("Timed out preparing the resume point. Try again.")
                return
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private func endResumeWait(message: String) {
        resumeGeneration += 1
        resumePreparation = nil
        resumeWaitMessage = message
        reattachFreshItemAtStart()
    }

    private func reattachFreshItemAtStart() {
        player.pause()
        isPlaying = false
        isBuffering = false
        currentTime = 0
        guard let session else {
            teardownItem()
            return
        }
        let item = AVPlayerItem(asset: makeAsset(for: session.url))
        player.replaceCurrentItem(with: item)
        observe(item)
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
        resumeWaitMessage = nil
        let hadResumePreparation = resumePreparation != nil
        resumeGeneration += 1
        resumePreparation = nil
        if hadResumePreparation {
            reattachFreshItemAtStart()
        }
        pausedForKeepalive = false
        stopSessionKeepalive()
        stallExtensionCount = 0
        lastStallProducedSeconds = 0
        startGeneration += 1
        let generation = startGeneration
        didStart = true
        hasEnded = false
        suggestedStart = nil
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
        nowPlaying.configureAudioSession()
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
        pausedForKeepalive = false
        stopSessionKeepalive()
        if resumePreparation != nil {
            cancelResumePreparation()
        }
        if !didStart {
            start(from: 0)
            return
        }
        nowPlaying.configureAudioSession()
        player.play()
        isPlaying = true
        nowPlaying.update(position: currentTime, duration: duration, isPlaying: true)
        startTicker()
    }

    public func pause() {
        startGeneration += 1
        if resumePreparation != nil {
            resumeGeneration += 1
            resumePreparation = nil
            reattachFreshItemAtStart()
        }
        player.pause()
        isPlaying = false
        updateCurrentTime()
        stopTicker()
        stallTask?.cancel()
        stallTask = nil
        isBuffering = false
        pausedForKeepalive = true
        startSessionKeepaliveIfNeeded()
        sendHeartbeat()
        nowPlaying.update(position: currentTime, duration: duration, isPlaying: false)
    }

    public func togglePlayPause() {
        isPlaying ? pause() : play()
    }

    public func seek(to seconds: Double) {
        guard status == .ready else { return }
        resumeWaitMessage = nil
        if resumePreparation != nil {
            cancelResumePreparation()
        }
        let limit = session?.mode == .hls ? scrubbableRange : seekableTimeRange
        currentTime = Self.clampedSeekTime(seconds, duration: duration, seekableRange: limit)
        let tolerance = CMTime(seconds: 0.25, preferredTimescale: 600)
        player.seek(
            to: CMTime(seconds: currentTime, preferredTimescale: 600),
            toleranceBefore: tolerance,
            toleranceAfter: tolerance
        )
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
        pausedForKeepalive = false
        stopSessionKeepalive()
        stopTicker()
        stallTask?.cancel()
        stallTask = nil
        resetTargetDuration()
        resumeGeneration += 1
        resumePreparation = nil
        resumeWaitMessage = nil
        player.pause()
        teardownItem()
        nowPlaying.deactivate()
        nowPlaying.deactivateAudioSession()

        if let sessionID = session?.sessionID, let api = client {
            Task {
                try? await api.endPlaybackSession(sessionID: sessionID)
            }
        }
        session = nil
        didStart = false
    }

    // MARK: - Subtitles

    /// Toggles captions for the current video: off when already visible, or on
    /// using the last selected track, falling back to the first advertised one.
    public func toggleSubtitles() async {
        let next = SubtitleSelection.nextSelection(
            current: selectedSubtitleID,
            preferred: preferredSubtitleID,
            tracks: subtitles
        )
        guard next != selectedSubtitleID else { return }
        await selectSubtitle(next)
    }

    public func selectSubtitle(_ id: String?) async {
        subtitleError = nil
        guard let id else {
            selectedSubtitleID = nil
            cues = []
            return
        }
        guard let track = subtitles.first(where: { $0.id == id }) else { return }
        selectedSubtitleID = id
        preferredSubtitleID = id
        do {
            let loaded = try await subtitleLoader.cues(
                for: resolvedURL(track.url),
                token: client?.configuration.token
            )
            guard selectedSubtitleID == id else { return }
            cues = loaded
        } catch {
            guard selectedSubtitleID == id else { return }
            // Leave captions off so the control reflects that nothing is drawn.
            selectedSubtitleID = nil
            cues = []
            subtitleError = error.localizedDescription
        }
    }

    // MARK: - Heartbeat

    private func startTicker() {
        guard ticker == nil, !hasEnded else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self else { return }
                self.tick()
            }
        }
    }

    private func stopTicker() {
        ticker?.cancel()
        ticker = nil
    }

    private func startSessionKeepaliveIfNeeded() {
        guard keepaliveTask == nil,
              pausedForKeepalive,
              status == .ready,
              let client,
              let session,
              session.mode == .hls,
              let sessionID = session.sessionID else {
            return
        }
        keepaliveTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                var interval = 5.0
                do {
                    let status = try await client.playbackSessionStatus(sessionID: sessionID)
                    guard !Task.isCancelled,
                          self.session?.sessionID == sessionID,
                          self.status == .ready,
                          self.pausedForKeepalive else {
                        return
                    }
                    if status.state == .failed {
                        self.stopSessionKeepalive()
                        self.discardFailedSession()
                        self.fail(
                            Self.encoderFailureDetail(status.error)
                                ?? "The server could not prepare this stream."
                        )
                        return
                    }
                    interval = Self.keepalivePollInterval(
                        expiresInSeconds: status.expiresInSeconds
                    )
                } catch let error as APIError where error.isNotFound {
                    guard !Task.isCancelled,
                          self.session?.sessionID == sessionID else {
                        return
                    }
                    self.session = nil
                    self.stopSessionKeepalive()
                    self.fail("The playback session expired. Try again.")
                    return
                } catch let error as APIError where error.statusCode == 502 {
                    guard !Task.isCancelled,
                          self.session?.sessionID == sessionID else {
                        return
                    }
                    self.stopSessionKeepalive()
                    self.fail(Self.playbackFailureMessage(for: error))
                    return
                } catch {
                    interval = 5
                }
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    private func stopSessionKeepalive() {
        keepaliveTask?.cancel()
        keepaliveTask = nil
    }

    private func tick() {
        guard status == .ready, !hasEnded else {
            stopTicker()
            return
        }
        updateCurrentTime()
        updateTimeRanges()
        isPlaying = player.timeControlStatus == .playing
        isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate

        if isBuffering, stallTask == nil {
            handleStall()
        }

        if isPlaying {
            stallTask?.cancel()
            stallTask = nil
            isBuffering = false
            isReusingSession = false
            stallExtensionCount = 0
            lastStallProducedSeconds = 0
        }

        if let size = player.currentItem?.presentationSize, size.width > 0, size.height > 0 {
            videoAspectRatio = Double(size.width / size.height)
            videoSize = size
        }
        if duration <= 0, let itemDuration = player.currentItem?.duration.seconds,
           itemDuration.isFinite, itemDuration > 0 {
            duration = itemDuration
        }

        if isPlaying, abs(currentTime - lastNowPlayingUpdate) >= 5 {
            lastNowPlayingUpdate = currentTime
            nowPlaying.update(position: currentTime, duration: duration, isPlaying: true)
        }

        if isPlaying, currentTime - lastHeartbeatPosition >= 15 {
            sendHeartbeat()
        }
    }

    private func updateCurrentTime() {
        let seconds = player.currentTime().seconds
        if seconds.isFinite {
            currentTime = max(0, seconds)
        }
    }

    private func updateTimeRanges() {
        guard let item = player.currentItem else {
            seekableTimeRange = nil
            bufferedTimeRange = nil
            return
        }
        seekableTimeRange = Self.resolvedTimeRange(
            from: item.seekableTimeRanges.map(\.timeRangeValue),
            previous: seekableTimeRange
        )
        bufferedTimeRange = Self.resolvedTimeRange(
            from: item.loadedTimeRanges.map(\.timeRangeValue),
            previous: bufferedTimeRange
        )
    }

    private func sendHeartbeat() {
        guard didStart, duration > 0, let api = client else { return }
        let position = min(currentTime, max(duration, 0))
        lastHeartbeatPosition = position
        let mediaID = mediaID
        let duration = duration
        let previous = heartbeatTask
        heartbeatTask = Task {
            if let previous {
                await previous.value
            }
            _ = try? await api.updateHistory(mediaID: mediaID, position: position, duration: duration)
        }
    }

    private func observe(_ item: AVPlayerItem) {
        teardownObservers()
        itemGeneration += 1
        let generation = itemGeneration

        itemObservers.append(
            item.observe(\.status, options: [.new, .initial]) { [weak self] item, _ in
                guard item.status == .failed else { return }
                let message = item.error?.localizedDescription
                    ?? "The media could not be played. Check the server and try again."
                Task { @MainActor [weak self] in
                    guard let self, self.itemGeneration == generation else { return }
                    self.handleFatalItemError(message)
                }
            }
        )

        let center = NotificationCenter.default
        notificationObservers.append(
            center.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.itemGeneration == generation else { return }
                    self.handleDidPlayToEnd()
                }
            }
        )
        notificationObservers.append(
            center.addObserver(
                forName: .AVPlayerItemFailedToPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] notification in
                let message = (notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?
                    .localizedDescription ?? "Playback stopped unexpectedly. Try again."
                Task { @MainActor [weak self] in
                    guard let self, self.itemGeneration == generation else { return }
                    self.handleFatalItemError(message)
                }
            }
        )
        notificationObservers.append(
            center.addObserver(
                forName: .AVPlayerItemPlaybackStalled,
                object: item,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.itemGeneration == generation else { return }
                    self.handleStall()
                }
            }
        )
    }

    private func teardownObservers() {
        itemObservers.forEach { $0.invalidate() }
        itemObservers.removeAll()
        for observer in notificationObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        notificationObservers.removeAll()
    }

    private func teardownItem() {
        teardownObservers()
        itemGeneration += 1
        seekableTimeRange = nil
        bufferedTimeRange = nil
        player.replaceCurrentItem(with: nil)
    }

    /// Ends a session that the server marked failed so Retry builds a new one
    /// instead of polling or reusing a terminal session.
    private func discardFailedSession() {
        guard let failedSession = session else { return }
        session = nil
        guard let sessionID = failedSession.sessionID, let api = client else { return }
        Task {
            try? await api.endPlaybackSession(sessionID: sessionID)
        }
    }

    private func fail(_ message: String) {
        guard status == .ready || status == .loading else { return }
        resumeGeneration += 1
        resumePreparation = nil
        isReusingSession = false
        pausedForKeepalive = false
        stopSessionKeepalive()
        stopTicker()
        stallTask?.cancel()
        stallTask = nil
        player.pause()
        updateCurrentTime()
        isPlaying = false
        isBuffering = false
        status = .failed(message)
        sendHeartbeat()
        nowPlaying.update(position: currentTime, duration: duration, isPlaying: false)
    }

    /// Handles a fatal item error. A reused session that the server has since
    /// cleaned up fails like any other item, so recover by rebuilding at the
    /// last position instead of showing the error overlay again.
    private func handleFatalItemError(_ message: String) {
        guard isReusingSession else {
            fail(message)
            return
        }
        let resume = currentTime
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.rebuildSession(resumingAt: resume)
        }
    }

    private func handleStall() {
        guard status == .ready, !hasEnded else { return }
        refreshTargetDurationIfNeeded()
        let timeout = Self.stallWatchdogSeconds(for: hlsTargetDurationSeconds)
        isBuffering = true
        stallTask?.cancel()
        stallTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(timeout))
            guard !Task.isCancelled, let self else { return }
            await self.confirmStall()
        }
    }

    private func confirmStall() async {
        guard status == .ready,
              player.timeControlStatus != .playing,
              !hasEnded else {
            return
        }

        if let session,
           session.mode == .hls,
           let sessionID = session.sessionID,
           let client {
            do {
                let sessionStatus = try await client.playbackSessionStatus(sessionID: sessionID)
                guard status == .ready,
                      player.timeControlStatus != .playing,
                      !hasEnded else {
                    return
                }
                if sessionStatus.state == .failed {
                    discardFailedSession()
                    fail(sessionStatus.error ?? "The server could not prepare this stream.")
                    return
                }
                if let targetDuration = sessionStatus.targetDuration {
                    hlsTargetDurationSeconds = Double(targetDuration)
                }
                if sessionStatus.state == .completed,
                   duration > 0,
                   currentTime + 1 >= duration {
                    handleDidPlayToEnd()
                    return
                }
                let producedThrough = sessionStatus.startSeconds + sessionStatus.producedSeconds
                if sessionStatus.state != .completed,
                   Self.shouldExtendStall(
                       producedSeconds: producedThrough,
                       lastProducedSeconds: lastStallProducedSeconds,
                       extensions: stallExtensionCount
                   ) {
                    lastStallProducedSeconds = producedThrough
                    stallExtensionCount += 1
                    handleStall()
                    return
                }
            } catch let error as APIError where error.isNotFound {
                self.session = nil
                fail("The playback session expired. Try again.")
                return
            } catch let error as APIError where error.statusCode == 502 {
                fail(Self.playbackFailureMessage(for: error))
                return
            } catch {
                // Fall through to the generic stall failure.
            }
        }

        handleFatalItemError("Playback stalled. Check your connection and try again.")
    }

    private func handleDidPlayToEnd() {
        guard status == .ready, !hasEnded else { return }
        hasEnded = true
        isPlaying = false
        isBuffering = false
        pausedForKeepalive = false
        stopSessionKeepalive()
        stopTicker()
        updateTimeRanges()
        stallTask?.cancel()
        stallTask = nil
        if duration <= 0, let seconds = player.currentItem?.duration.seconds,
           seconds.isFinite, seconds > 0 {
            duration = seconds
        }
        if duration > 0 {
            currentTime = duration
        }
        sendHeartbeat()
        nowPlaying.update(position: currentTime, duration: duration, isPlaying: false)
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

    private static func playbackFailureMessage(for error: APIError) -> String {
        guard error.statusCode == 502 else { return error.localizedDescription }
        if let message = encoderFailureDetail(error.message) {
            return message
        }
        return "The server could not transcode this stream. Try again later."
    }

    /// Contract v11.5.0: a failed transcode reports the encoder failure summary
    /// followed by a bounded tail of the ffmpeg stderr output, with server
    /// paths already redacted. Keep the whole detail so the user can see why
    /// the encoder stopped, but trim it and cap the length so a long stderr
    /// tail cannot dominate the failure screen.
    static func encoderFailureDetail(_ detail: String?) -> String? {
        guard let detail else { return nil }
        let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.count > maxEncoderFailureDetailCharacters else { return trimmed }
        return String(trimmed.prefix(maxEncoderFailureDetailCharacters)) + "…"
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

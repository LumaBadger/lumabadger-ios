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
    public private(set) var suggestedStart: Double?
    public private(set) var hasEnded = false
    public private(set) var seekableTimeRange: ClosedRange<Double>?
    public private(set) var bufferedTimeRange: ClosedRange<Double>?
    public var gravity: AVLayerVideoGravity = .resizeAspect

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
    private var hlsTargetDurationSeconds: Double?
    private var isReusingSession = false

    private static let defaultStallWatchdogSeconds = 30.0

    static func stallWatchdogSeconds(for targetDuration: Double?) -> Double {
        guard let targetDuration, targetDuration.isFinite, targetDuration > 0 else {
            return defaultStallWatchdogSeconds
        }
        return max(defaultStallWatchdogSeconds, targetDuration * 2)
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
        async let detailsValue: MediaDetails? = try? await client.mediaDetails(mediaID: mediaID)
        async let historyValue: [HistoryEntry]? = try? await client.history()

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

        let details = await detailsValue
        self.session = session
        resetTargetDuration()
        duration = session.durationSeconds ?? details?.durationSeconds ?? 0
        videoAspectRatio = details?.displayAspectRatio
        subtitles = session.subtitles.isEmpty
            ? fallbackSubtitles(from: details)
            : session.subtitles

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
            let duration = await client.hlsTargetDuration(for: url)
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
            start(from: resume)
            return
        }
        await rebuildSession(resumingAt: resume)
    }

    private func rebuildSession(resumingAt resume: Double) async {
        isReusingSession = false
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
            start(from: resume)
        }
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
        player.pause()
        isPlaying = false
        updateCurrentTime()
        stopTicker()
        stallTask?.cancel()
        stallTask = nil
        isBuffering = false
        sendHeartbeat()
        nowPlaying.update(position: currentTime, duration: duration, isPlaying: false)
    }

    public func togglePlayPause() {
        isPlaying ? pause() : play()
    }

    public func seek(to seconds: Double) {
        guard status == .ready else { return }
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
        stopTicker()
        stallTask?.cancel()
        stallTask = nil
        resetTargetDuration()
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
        }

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

    private func fail(_ message: String) {
        guard status == .ready || status == .loading else { return }
        isReusingSession = false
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
            guard self.status == .ready,
                  self.player.timeControlStatus != .playing,
                  !self.hasEnded else {
                return
            }
            self.handleFatalItemError("Playback stalled. Check your connection and try again.")
        }
    }

    private func handleDidPlayToEnd() {
        guard status == .ready, !hasEnded else { return }
        hasEnded = true
        isPlaying = false
        isBuffering = false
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

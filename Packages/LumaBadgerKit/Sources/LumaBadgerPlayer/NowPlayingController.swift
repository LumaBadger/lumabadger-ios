import Foundation
import MediaPlayer
import AVFoundation
import LumaBadgerCore

#if os(iOS)
import UIKit
#endif

/// Publishes now-playing metadata and maps Lock Screen / Control Center
/// commands onto the active playback controller.
@MainActor
public final class NowPlayingController {
    public var onPlay: (@MainActor () -> Void)?
    public var onPause: (@MainActor () -> Void)?
    public var onToggle: (@MainActor () -> Void)?
    public var onSkipForward: (@MainActor () -> Void)?
    public var onSkipBackward: (@MainActor () -> Void)?
    public var onSeek: (@MainActor (Double) -> Void)?
    public var onInterruption: (@MainActor (AudioInterruptionPhase) -> Void)?
    public var onRouteChange: (@MainActor (AudioRouteChangeReason) -> Void)?

    private let commandCenter = MPRemoteCommandCenter.shared()
    private let infoCenter = MPNowPlayingInfoCenter.default()
    private var configured = false
    private var isAudio = false
    private var observers: [NSObjectProtocol] = []

    public init() {}

    public func configureAudioSession() {
        #if os(iOS)
        Self.audioSessionQueue.async {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .default, options: [])
            try? session.setActive(true)
        }
        #endif
    }

    #if os(iOS)
    private nonisolated static let audioSessionQueue = DispatchQueue(
        label: "org.lumabadger.audio-session",
        qos: .userInitiated
    )
    #endif

    public func deactivateAudioSession() {
        #if os(iOS)
        Self.audioSessionQueue.async {
            try? AVAudioSession.sharedInstance().setActive(
                false,
                options: .notifyOthersOnDeactivation
            )
        }
        #endif
    }

    public func activate(
        title: String,
        duration: Double,
        position: Double,
        isPlaying: Bool,
        isAudio: Bool
    ) {
        self.isAudio = isAudio
        configureCommandsIfNeeded()
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if isAudio {
            info[MPMediaItemPropertyMediaType] = MPMediaType.music.rawValue
            info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue
        } else {
            info[MPMediaItemPropertyMediaType] = MPMediaType.movie.rawValue
            info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.video.rawValue
        }
        infoCenter.nowPlayingInfo = info
        startObservingAudioSession()
    }

    public func update(position: Double, duration: Double, isPlaying: Bool) {
        guard var info = infoCenter.nowPlayingInfo else { return }
        info[MPMediaItemPropertyPlaybackDuration] = duration
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        infoCenter.nowPlayingInfo = info
    }

    public func deactivate() {
        stopObservingAudioSession()
        infoCenter.nowPlayingInfo = nil
        infoCenter.playbackState = .stopped
        commandCenter.playCommand.isEnabled = false
        commandCenter.pauseCommand.isEnabled = false
        commandCenter.togglePlayPauseCommand.isEnabled = false
        commandCenter.skipForwardCommand.isEnabled = false
        commandCenter.skipBackwardCommand.isEnabled = false
        commandCenter.changePlaybackPositionCommand.isEnabled = false
    }

    private func startObservingAudioSession() {
        #if os(iOS)
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        observers.append(
            center.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: session,
                queue: .main
            ) { [weak self] notification in
                guard let phase = Self.interruptionPhase(from: notification) else { return }
                Task { @MainActor in self?.onInterruption?(phase) }
            }
        )
        observers.append(
            center.addObserver(
                forName: AVAudioSession.routeChangeNotification,
                object: session,
                queue: .main
            ) { [weak self] notification in
                let reason = Self.routeChangeReason(from: notification)
                Task { @MainActor in self?.onRouteChange?(reason) }
            }
        )
        #endif
    }

    private func stopObservingAudioSession() {
        #if os(iOS)
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        #endif
    }

    #if os(iOS)
    nonisolated private static func interruptionPhase(from notification: Notification) -> AudioInterruptionPhase? {
        guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else {
            return nil
        }
        switch type {
        case .began:
            return .began
        case .ended:
            let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
            return .ended(shouldResume: options.contains(.shouldResume))
        @unknown default:
            return nil
        }
    }

    nonisolated private static func routeChangeReason(from notification: Notification) -> AudioRouteChangeReason {
        guard let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else {
            return .other
        }
        switch reason {
        case .oldDeviceUnavailable:
            return .oldDeviceUnavailable
        case .newDeviceAvailable:
            return .newDeviceAvailable
        default:
            return .other
        }
    }
    #endif

    private func configureCommandsIfNeeded() {
        guard !configured else { return }
        configured = true

        commandCenter.playCommand.removeTarget(nil)
        commandCenter.pauseCommand.removeTarget(nil)
        commandCenter.togglePlayPauseCommand.removeTarget(nil)
        commandCenter.skipForwardCommand.removeTarget(nil)
        commandCenter.skipBackwardCommand.removeTarget(nil)
        commandCenter.changePlaybackPositionCommand.removeTarget(nil)

        commandCenter.playCommand.isEnabled = true
        commandCenter.pauseCommand.isEnabled = true
        commandCenter.togglePlayPauseCommand.isEnabled = true
        commandCenter.skipForwardCommand.isEnabled = true
        commandCenter.skipForwardCommand.preferredIntervals = [15]
        commandCenter.skipBackwardCommand.isEnabled = true
        commandCenter.skipBackwardCommand.preferredIntervals = [15]
        commandCenter.changePlaybackPositionCommand.isEnabled = true

        commandCenter.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onPlay?() }
            return .success
        }
        commandCenter.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onPause?() }
            return .success
        }
        commandCenter.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onToggle?() }
            return .success
        }
        commandCenter.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onSkipForward?() }
            return .success
        }
        commandCenter.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onSkipBackward?() }
            return .success
        }
        commandCenter.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let position = positionEvent.positionTime
            Task { @MainActor in self?.onSeek?(position) }
            return .success
        }
    }
}

import Foundation

/// A platform-neutral view of AVAudioSession interruption events so the
/// response rules can be unit-tested without touching real audio hardware.
public enum AudioInterruptionPhase: Equatable, Sendable {
    case began
    case ended(shouldResume: Bool)
}

/// A platform-neutral subset of AVAudioSession route-change reasons.
public enum AudioRouteChangeReason: Equatable, Sendable {
    case oldDeviceUnavailable
    case newDeviceAvailable
    case other
}

/// The action playback should take in response to an audio-session event.
public enum AudioSessionResponse: Equatable, Sendable {
    case none
    case pause
    case resume
}

public enum AudioSessionPolicy {
    public static func response(
        to interruption: AudioInterruptionPhase,
        wasPlaying: Bool
    ) -> AudioSessionResponse {
        switch interruption {
        case .began:
            return wasPlaying ? .pause : .none
        case let .ended(shouldResume):
            return (shouldResume && wasPlaying) ? .resume : .none
        }
    }

    public static func response(
        to routeChange: AudioRouteChangeReason,
        wasPlaying: Bool
    ) -> AudioSessionResponse {
        switch routeChange {
        case .oldDeviceUnavailable:
            return wasPlaying ? .pause : .none
        case .newDeviceAvailable, .other:
            return .none
        }
    }
}

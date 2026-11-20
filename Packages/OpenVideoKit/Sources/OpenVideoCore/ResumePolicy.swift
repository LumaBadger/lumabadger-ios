import Foundation

/// What the player should do when the user opens a previously watched item.
public enum ResumeDecision: Equatable, Sendable {
    case restart
    case resume(at: Double)
    case completed
}

public enum ResumePolicy {
    /// Anything under thirty seconds of progress is treated as "not started".
    public static let minimumResumePosition: Double = 30
    /// Progress at or beyond this fraction of the duration marks the item complete.
    public static let completionFraction: Double = 0.9

    public static func decision(position: Double, duration: Double?) -> ResumeDecision {
        let position = max(position, 0)
        guard position >= minimumResumePosition else { return .restart }
        if let duration, duration > 0, position / duration >= completionFraction {
            return .completed
        }
        return .resume(at: position)
    }
}

import Foundation

/// Wording for the captions control when no subtitle tracks are loaded, so a
/// missing button never looks like a missing feature.
public enum SubtitleAvailability {
    public static func unavailableMessage(reportedCount: Int?) -> String {
        if let reportedCount, reportedCount > 0 {
            let tracks = reportedCount == 1 ? "track" : "tracks"
            return "Your server reports \(reportedCount) subtitle \(tracks), but this playback session did not include them."
        }
        return "No subtitles available for this video."
    }
}

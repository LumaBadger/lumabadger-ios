import Foundation
import LumaBadgerCore

/// Decides which subtitle track a toggle should select.
///
/// Tapping the subtitle control while captions are visible turns them off.
/// Turning them back on restores the most recently used track when it is still
/// available, otherwise it picks the first advertised track.
public enum SubtitleSelection {
    public static func nextSelection(
        current: String?,
        preferred: String?,
        tracks: [SubtitleTrack]
    ) -> String? {
        if current != nil {
            return nil
        }
        guard !tracks.isEmpty else { return nil }
        if let preferred, tracks.contains(where: { $0.id == preferred }) {
            return preferred
        }
        return tracks.first?.id
    }
}

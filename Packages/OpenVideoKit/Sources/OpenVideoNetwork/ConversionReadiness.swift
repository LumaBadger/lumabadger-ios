import Foundation

/// Identifies the server error codes that mean offline conversion is not
/// currently operational.
///
/// Contract v11.4.0 recomputes conversion readiness on every
/// `GET /api/v1/server/info` call and advertises `download_jobs` and
/// `download_quality_renditions` only while the server can transcode. The
/// readiness can be lost at any time, in which case the server answers with
/// one of these codes and the cached capability list becomes stale.
public enum ConversionReadiness {
    /// The server cannot run the transcoding tools.
    public static let ffmpegUnavailableCode = "FFMPEG_UNAVAILABLE"

    /// The server has too little free disk space to transcode.
    public static let diskLowCode = "DISK_LOW"

    /// Whether the given server error code signals lost conversion readiness.
    public static func isReadinessLoss(code: String?) -> Bool {
        guard let code else { return false }
        return code == ffmpegUnavailableCode || code == diskLowCode
    }
}

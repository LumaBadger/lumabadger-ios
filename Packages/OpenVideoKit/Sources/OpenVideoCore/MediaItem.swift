import Foundation

public enum MediaOrientation: String, Codable, Sendable {
    case portrait
    case landscape
    case square
}

/// A single entry returned by the server's virtual file browser.
public struct MediaItem: Identifiable, Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case folder
        case video
        case audio
        case other
    }

    public var id: String
    public var name: String
    public var path: String
    public var kind: Kind
    public var sizeBytes: Int64?
    public var durationSeconds: Double?
    public var width: Int?
    public var height: Int?
    public var rotationDegrees: Int?
    public var mimeType: String?
    public var subtitleCount: Int?
    public var modifiedAt: Date?

    public init(
        id: String,
        name: String,
        path: String,
        kind: Kind,
        sizeBytes: Int64? = nil,
        durationSeconds: Double? = nil,
        width: Int? = nil,
        height: Int? = nil,
        rotationDegrees: Int? = nil,
        mimeType: String? = nil,
        subtitleCount: Int? = nil,
        modifiedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.path = path
        self.kind = kind
        self.sizeBytes = sizeBytes
        self.durationSeconds = durationSeconds
        self.width = width
        self.height = height
        self.rotationDegrees = rotationDegrees
        self.mimeType = mimeType
        self.subtitleCount = subtitleCount
        self.modifiedAt = modifiedAt
    }

    /// The aspect ratio the video should be displayed at, accounting for
    /// rotation metadata. Nil when the server did not report dimensions.
    public var displayAspectRatio: Double? {
        guard let width, let height, width > 0, height > 0 else { return nil }
        let isQuarterTurned = ((rotationDegrees ?? 0) % 180 + 180) % 180 == 90
        let effectiveWidth = isQuarterTurned ? height : width
        let effectiveHeight = isQuarterTurned ? width : height
        return Double(effectiveWidth) / Double(effectiveHeight)
    }

    public var orientation: MediaOrientation {
        guard let ratio = displayAspectRatio else { return .landscape }
        if abs(ratio - 1) < 0.05 {
            return .square
        }
        return ratio < 1 ? .portrait : .landscape
    }

    public var isPlayable: Bool {
        kind == .video || kind == .audio
    }
}

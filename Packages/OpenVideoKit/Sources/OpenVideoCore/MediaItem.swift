import Foundation

public struct MediaStreamInfo: Codable, Hashable, Sendable {
    public var index: Int
    public var codecType: String
    public var codecName: String?
    public var width: Int?
    public var height: Int?
    public var sampleAspectRatio: String?
    public var displayAspectRatio: String?
    public var aspectRatio: Double?
    public var rotationDegrees: Int?
    public var sampleRate: Int?
    public var channels: Int?
    public var channelLayout: String?
    public var language: String?
    public var title: String?

    public init(
        index: Int,
        codecType: String,
        codecName: String? = nil,
        width: Int? = nil,
        height: Int? = nil,
        sampleAspectRatio: String? = nil,
        displayAspectRatio: String? = nil,
        aspectRatio: Double? = nil,
        rotationDegrees: Int = 0,
        sampleRate: Int? = nil,
        channels: Int? = nil,
        channelLayout: String? = nil,
        language: String? = nil,
        title: String? = nil
    ) {
        self.index = index
        self.codecType = codecType
        self.codecName = codecName
        self.width = width
        self.height = height
        self.sampleAspectRatio = sampleAspectRatio
        self.displayAspectRatio = displayAspectRatio
        self.aspectRatio = aspectRatio
        self.rotationDegrees = rotationDegrees
        self.sampleRate = sampleRate
        self.channels = channels
        self.channelLayout = channelLayout
        self.language = language
        self.title = title
    }

    public var isVideo: Bool { codecType == "video" }
    public var isAudio: Bool { codecType == "audio" }
    public var isSubtitle: Bool { codecType == "subtitle" }
}

public struct MediaDetails: Codable, Hashable, Sendable {
    public var formatName: String?
    public var durationSeconds: Double?
    public var streams: [MediaStreamInfo]

    public init(
        formatName: String? = nil,
        durationSeconds: Double? = nil,
        streams: [MediaStreamInfo]
    ) {
        self.formatName = formatName
        self.durationSeconds = durationSeconds
        self.streams = streams
    }

    public var videoStream: MediaStreamInfo? {
        streams.first(where: \.isVideo)
    }

    public var audioStreams: [MediaStreamInfo] {
        streams.filter(\.isAudio)
    }

    public var subtitleStreams: [MediaStreamInfo] {
        streams.filter(\.isSubtitle)
    }

    public var displayAspectRatio: Double? {
        guard let video = videoStream else { return nil }
        if let ratio = video.aspectRatio, ratio > 0 {
            return ratio
        }
        guard let width = video.width, let height = video.height, width > 0, height > 0 else {
            return nil
        }
        let rotation = video.rotationDegrees ?? 0
        let quarterTurned = ((rotation % 180) + 180) % 180 == 90
        return quarterTurned
            ? Double(height) / Double(width)
            : Double(width) / Double(height)
    }
}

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
        case image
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

    public var isImage: Bool {
        kind == .image
    }

    public var fileExtension: String {
        (name as NSString).pathExtension.lowercased()
    }

    /// Whether this original file can be opened by AVFoundation after download.
    public var supportsOfflinePlayback: Bool {
        switch kind {
        case .video:
            return ["mp4", "m4v", "mov"].contains(fileExtension)
        case .audio:
            return ["m4a", "mp3", "wav", "aif", "aiff", "caf", "aac", "adts", "alac"].contains(fileExtension)
        default:
            return false
        }
    }
}

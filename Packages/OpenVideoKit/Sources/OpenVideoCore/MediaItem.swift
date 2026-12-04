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
    public var rotationDegrees: Int
    public var sampleRate: Int?
    public var channels: Int?
    public var channelLayout: String?
    public var language: String?
    public var title: String?
    public var attachedPic: Bool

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
        title: String? = nil,
        attachedPic: Bool = false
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
        self.attachedPic = attachedPic
    }

    public var isVideo: Bool { codecType == "video" }
    public var isAudio: Bool { codecType == "audio" }
    public var isSubtitle: Bool { codecType == "subtitle" }

    private enum CodingKeys: String, CodingKey {
        case index
        case codecType
        case codecName
        case width
        case height
        case sampleAspectRatio
        case displayAspectRatio
        case aspectRatio
        case rotationDegrees
        case sampleRate
        case channels
        case channelLayout
        case language
        case title
        case attachedPic
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.index = try container.decode(Int.self, forKey: .index)
        self.codecType = try container.decode(String.self, forKey: .codecType)
        self.codecName = try container.decode(String?.self, forKey: .codecName)
        self.width = try container.decode(Int?.self, forKey: .width)
        self.height = try container.decode(Int?.self, forKey: .height)
        self.sampleAspectRatio = try container.decode(String?.self, forKey: .sampleAspectRatio)
        self.displayAspectRatio = try container.decode(String?.self, forKey: .displayAspectRatio)
        self.aspectRatio = try container.decode(Double?.self, forKey: .aspectRatio)
        self.rotationDegrees = try container.decode(Int.self, forKey: .rotationDegrees)
        self.sampleRate = try container.decode(Int?.self, forKey: .sampleRate)
        self.channels = try container.decode(Int?.self, forKey: .channels)
        self.channelLayout = try container.decode(String?.self, forKey: .channelLayout)
        self.language = try container.decode(String?.self, forKey: .language)
        self.title = try container.decode(String?.self, forKey: .title)
        self.attachedPic = try container.decode(Bool.self, forKey: .attachedPic)
    }
}

public struct MediaDetails: Codable, Hashable, Sendable {
    public var formatName: String?
    public var durationSeconds: Double?
    public var streams: [MediaStreamInfo]

    private enum CodingKeys: String, CodingKey {
        case formatName
        case durationSeconds
        case streams
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.formatName = try container.decode(String?.self, forKey: .formatName)
        self.durationSeconds = try container.decode(Double?.self, forKey: .durationSeconds)
        self.streams = try container.decode([MediaStreamInfo].self, forKey: .streams)
    }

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
        let rotation = video.rotationDegrees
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

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case path
        case kind
        case sizeBytes
        case durationSeconds
        case width
        case height
        case rotationDegrees
        case mimeType
        case subtitleCount
        case modifiedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.path = try container.decode(String.self, forKey: .path)
        let rawKind = try container.decode(String.self, forKey: .kind)
        self.kind = Kind(rawValue: rawKind) ?? .other
        self.sizeBytes = try container.decode(Int64?.self, forKey: .sizeBytes)
        self.durationSeconds = try container.decodeIfPresent(Double.self, forKey: .durationSeconds)
        self.width = try container.decodeIfPresent(Int.self, forKey: .width)
        self.height = try container.decodeIfPresent(Int.self, forKey: .height)
        self.rotationDegrees = try container.decodeIfPresent(Int.self, forKey: .rotationDegrees)
        self.mimeType = try container.decodeIfPresent(String.self, forKey: .mimeType)
        self.subtitleCount = try container.decodeIfPresent(Int.self, forKey: .subtitleCount)
        self.modifiedAt = try container.decode(Date?.self, forKey: .modifiedAt)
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

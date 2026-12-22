import Foundation
import LumaBadgerCore

/// Wire representation of a conversion-and-download job.
struct DownloadJobResponse: Decodable, Sendable {
    var id: String
    var mediaID: String
    var status: DownloadJobStatus
    var profile: String
    var fileExtension: String
    var progress: Double?
    var sizeBytes: Int64?
    var errorCode: String?
    var errorMessage: String?
    var createdAt: Date
    var updatedAt: Date
    var readyAt: Date?
    var expiresAt: Date?
    var fileURL: URL?

    enum CodingKeys: String, CodingKey {
        case id
        case mediaID = "mediaId"
        case status
        case profile
        case fileExtension = "extension"
        case progress
        case sizeBytes
        case errorCode
        case errorMessage
        case createdAt
        case updatedAt
        case readyAt
        case expiresAt
        case fileURL = "fileUrl"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.mediaID = try container.decode(String.self, forKey: .mediaID)
        let rawStatus = try container.decode(String.self, forKey: .status)
        guard let status = DownloadJobStatus(rawValue: rawStatus) else {
            throw DecodingError.dataCorruptedError(
                forKey: .status,
                in: container,
                debugDescription: "Unknown download job status '\(rawStatus)'."
            )
        }
        self.status = status
        self.profile = try container.decode(String.self, forKey: .profile)
        self.fileExtension = try container.decode(String.self, forKey: .fileExtension)
        self.progress = try container.decode(Double?.self, forKey: .progress)
        self.sizeBytes = try container.decode(Int64?.self, forKey: .sizeBytes)
        self.errorCode = try container.decode(String?.self, forKey: .errorCode)
        self.errorMessage = try container.decode(String?.self, forKey: .errorMessage)
        self.createdAt = Date(timeIntervalSince1970: Double(try container.decode(Int.self, forKey: .createdAt)))
        self.updatedAt = Date(timeIntervalSince1970: Double(try container.decode(Int.self, forKey: .updatedAt)))
        if let ready = try container.decode(Int?.self, forKey: .readyAt) {
            self.readyAt = Date(timeIntervalSince1970: Double(ready))
        }
        if let expires = try container.decode(Int?.self, forKey: .expiresAt) {
            self.expiresAt = Date(timeIntervalSince1970: Double(expires))
        }
        if let fileURL = try container.decode(String?.self, forKey: .fileURL) {
            self.fileURL = URL(string: fileURL)
        }
    }

    func model() -> DownloadJob {
        DownloadJob(
            id: id,
            mediaID: mediaID,
            status: status,
            profile: profile,
            fileExtension: fileExtension,
            progress: progress.map { min(max($0, 0), 1) },
            sizeBytes: sizeBytes,
            errorCode: errorCode,
            errorMessage: errorMessage,
            createdAt: createdAt,
            updatedAt: updatedAt,
            readyAt: readyAt,
            expiresAt: expiresAt,
            fileURL: fileURL
        )
    }
}

struct DownloadListing: Decodable, Sendable {
    var items: [DownloadJobResponse]
    var total: Int
    var offset: Int
    var limit: Int
    var hasMore: Bool
}

struct CreateDownloadJobRequest: Encodable, Sendable {
    let mediaID: String
    let quality: String?
    let clientCapabilities: ClientPlaybackCapabilities?

    enum CodingKeys: String, CodingKey {
        case mediaID = "media_id"
        case quality
        case clientCapabilities = "client_capabilities"
    }
}

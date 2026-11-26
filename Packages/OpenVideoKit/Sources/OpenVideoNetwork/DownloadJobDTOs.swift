import Foundation
import OpenVideoCore

/// Wire representation of a conversion-and-download job. The server uses
/// snake_case keys, but older responses may use `id`/`jobId` and camelCase
/// timestamps, so decoding stays deliberately tolerant.
struct DownloadJobDTO: Decodable, Sendable {
    var jobID: String
    var mediaID: String?
    var status: String
    var progress: Double?
    var sizeBytes: Int64?
    var expiresAt: Date?
    var errorCode: String?
    var errorMessage: String?
    var artifactExtension: String?
    var quality: String?

    enum Keys: String, CodingKey {
        case jobID = "job_id"
        case id
        case jobId
        case mediaID = "media_id"
        case mediaId
        case status
        case progress
        case sizeBytes = "size_bytes"
        case size
        case expiresAt = "expires_at"
        case expiresAtCamel = "expiresAt"
        case errorCode = "error_code"
        case error
        case code
        case message
        case detail
        case artifactExtension = "artifact_extension"
        case fileExtension = "extension"
        case filename
        case quality
        case job
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)

        if let nested = try? container.decodeIfPresent(DownloadJobDTO.self, forKey: .job) {
            self = nested
            return
        }

        guard let jobID = container.firstString(forKeys: [.jobID, .id, .jobId]) else {
            throw DecodingError.keyNotFound(
                Keys.jobID,
                DecodingError.Context(
                    codingPath: container.codingPath,
                    debugDescription: "Download job response did not include an id."
                )
            )
        }

        let errorValue = container.firstString(forKeys: [.error])
        let code = container.firstString(forKeys: [.errorCode, .code])
            ?? (errorValue?.contains(" ") == false ? errorValue : nil)
        let message = container.firstString(forKeys: [.message, .detail])
            ?? (errorValue?.contains(" ") == true ? errorValue : nil)

        let extensionValue = container.firstString(forKeys: [.artifactExtension, .fileExtension])
            ?? container.firstString(forKeys: [.filename]).map { ($0 as NSString).pathExtension }

        self.jobID = jobID
        self.mediaID = container.firstString(forKeys: [.mediaID, .mediaId])
        self.status = container.firstString(forKeys: [.status]) ?? "queued"
        self.progress = container.firstDouble(forKeys: [.progress])
        self.sizeBytes = container.firstInt64(forKeys: [.sizeBytes, .size])
        self.expiresAt = container.firstDate(forKeys: [.expiresAt, .expiresAtCamel])
        self.errorCode = code
        self.errorMessage = message
        self.artifactExtension = extensionValue?.isEmpty == true ? nil : extensionValue
        self.quality = container.firstString(forKeys: [.quality])
    }

    func model() -> DownloadJob {
        let normalizedProgress: Double
        if let progress {
            let value = progress > 1 && progress <= 100 ? progress / 100 : progress
            normalizedProgress = min(max(value, 0), 1)
        } else {
            normalizedProgress = 0
        }
        return DownloadJob(
            id: jobID,
            mediaID: mediaID,
            status: DownloadJobStatus(rawValue: status) ?? .unknown,
            progress: normalizedProgress,
            sizeBytes: sizeBytes,
            expiresAt: expiresAt,
            errorCode: errorCode,
            errorMessage: errorMessage,
            artifactExtension: artifactExtension,
            quality: quality.flatMap(DownloadQuality.init(rawValue:))
        )
    }
}

struct DownloadJobListEnvelope: Decodable, Sendable {
    var jobs: [DownloadJobDTO]

    enum Keys: String, CodingKey {
        case jobs
        case downloads
        case items
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        if let jobs = try? container.decode([DownloadJobDTO].self, forKey: .jobs) {
            self.jobs = jobs
        } else if let downloads = try? container.decode([DownloadJobDTO].self, forKey: .downloads) {
            self.jobs = downloads
        } else if let items = try? container.decode([DownloadJobDTO].self, forKey: .items) {
            self.jobs = items
        } else {
            self.jobs = []
        }
    }
}

struct CreateDownloadJobRequest: Encodable, Sendable {
    let mediaID: String
    let quality: String?

    enum CodingKeys: String, CodingKey {
        case mediaID = "media_id"
        case quality
    }
}

private extension KeyedDecodingContainer where Key == DownloadJobDTO.Keys {
    func firstString(forKeys keys: [Key]) -> String? {
        for key in keys {
            if let value = try? decodeIfPresent(String.self, forKey: key) {
                return value
            }
        }
        return nil
    }

    func firstInt64(forKeys keys: [Key]) -> Int64? {
        for key in keys {
            if let value = try? decodeIfPresent(Int64.self, forKey: key) {
                return value
            }
            if let value = try? decodeIfPresent(Double.self, forKey: key) {
                return Int64(value)
            }
        }
        return nil
    }

    func firstDouble(forKeys keys: [Key]) -> Double? {
        for key in keys {
            if let value = try? decodeIfPresent(Double.self, forKey: key) {
                return value
            }
        }
        return nil
    }

    func firstDate(forKeys keys: [Key]) -> Date? {
        for key in keys {
            if let seconds = try? decodeIfPresent(Double.self, forKey: key) {
                return Date(timeIntervalSince1970: seconds)
            }
            if let string = try? decodeIfPresent(String.self, forKey: key) {
                if let date = ISO8601DateFormatter().date(from: string) {
                    return date
                }
                if let seconds = Double(string) {
                    return Date(timeIntervalSince1970: seconds)
                }
            }
        }
        return nil
    }
}

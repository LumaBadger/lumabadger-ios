import Foundation
import GRDB
import OpenVideoCore

public struct OfflineMediaRepository: Sendable {
    private let database: AppDatabase

    public init(database: AppDatabase) {
        self.database = database
    }

    public func all() throws -> [OfflineMedia] {
        try database.writer.read { db in
            try OfflineMediaRecord
                .fetchAll(db, sql: "SELECT * FROM offline_media ORDER BY updated_at DESC")
                .compactMap(\.media)
        }
    }

    public func find(id: String) throws -> OfflineMedia? {
        try database.writer.read { db in
            try OfflineMediaRecord.fetchOne(db, key: id)?.media
        }
    }

    public func save(_ media: OfflineMedia) throws {
        try database.writer.write { db in
            try OfflineMediaRecord(media: media).save(db)
        }
    }

    public func updateState(id: String, state: DownloadState, at date: Date = Date()) throws {
        try database.writer.write { db in
            guard var record = try OfflineMediaRecord.fetchOne(db, key: id) else { return }
            record.state = state.rawValue
            record.updatedAt = date.timeIntervalSince1970
            try record.save(db)
        }
    }

    public func updateProgress(id: String, downloadedBytes: Int64, totalBytes: Int64, at date: Date = Date()) throws {
        try database.writer.write { db in
            guard var record = try OfflineMediaRecord.fetchOne(db, key: id) else { return }
            record.downloadedBytes = downloadedBytes
            if totalBytes > 0 {
                record.totalBytes = totalBytes
            }
            if record.state == DownloadState.downloading.rawValue
                || record.state == DownloadState.pending.rawValue {
                record.state = DownloadState.downloading.rawValue
            }
            record.updatedAt = date.timeIntervalSince1970
            try record.save(db)
        }
    }

    /// Mirrors a server conversion job into the local registry. Terminal
    /// failures keep the server's code and message so the UI can explain them.
    public func updateJob(id: String, job: DownloadJob, at date: Date = Date()) throws {
        try database.writer.write { db in
            guard var record = try OfflineMediaRecord.fetchOne(db, key: id) else { return }
            record.jobID = job.id
            record.serverStatus = job.status.rawValue
            record.jobProgress = job.progress
            record.expiresAt = job.expiresAt?.timeIntervalSince1970
            record.errorCode = job.errorCode
            if let extensionName = job.artifactExtension, !extensionName.isEmpty {
                record.artifactExtension = extensionName
            }
            if let size = job.sizeBytes, size > 0 {
                record.totalBytes = size
            }

            switch job.status {
            case .queued:
                record.state = DownloadState.queued.rawValue
                record.errorMessage = nil
            case .converting:
                record.state = DownloadState.converting.rawValue
                record.errorMessage = nil
            case .ready:
                record.state = DownloadState.pending.rawValue
                record.errorMessage = nil
            case .failed:
                record.state = DownloadState.failed.rawValue
                record.errorMessage = job.errorMessage
                    ?? job.errorCode
                    ?? "The server could not convert this file."
            case .canceled:
                record.state = DownloadState.failed.rawValue
                record.errorMessage = job.errorMessage ?? "The conversion was canceled."
            case .expired:
                record.state = DownloadState.failed.rawValue
                record.errorMessage = job.errorMessage
                    ?? "The converted file expired before it was downloaded."
            case .unknown:
                record.state = DownloadState.failed.rawValue
                record.errorMessage = job.errorMessage
                    ?? "The server reported an unrecognized conversion status."
            }

            record.updatedAt = date.timeIntervalSince1970
            try record.save(db)
        }
    }

    public func markCompleted(id: String, localPath: String, totalBytes: Int64, at date: Date = Date()) throws {
        try database.writer.write { db in
            guard var record = try OfflineMediaRecord.fetchOne(db, key: id) else { return }
            record.state = DownloadState.completed.rawValue
            record.localPath = localPath
            record.totalBytes = totalBytes
            record.downloadedBytes = totalBytes
            record.jobProgress = 1
            record.errorMessage = nil
            record.errorCode = nil
            record.resumeData = nil
            if record.jobID != nil {
                record.serverStatus = DownloadJobStatus.ready.rawValue
            }
            record.updatedAt = date.timeIntervalSince1970
            try record.save(db)
        }
    }

    public func markAcknowledged(id: String, at date: Date = Date()) throws {
        try database.writer.write { db in
            guard var record = try OfflineMediaRecord.fetchOne(db, key: id) else { return }
            record.acknowledged = true
            record.updatedAt = date.timeIntervalSince1970
            try record.save(db)
        }
    }

    public func saveResumeData(
        id: String,
        data: Data,
        message: String? = nil,
        code: String? = nil,
        at date: Date = Date()
    ) throws {
        try database.writer.write { db in
            guard var record = try OfflineMediaRecord.fetchOne(db, key: id) else { return }
            record.resumeData = data
            record.state = DownloadState.paused.rawValue
            record.errorMessage = message
            record.errorCode = code
            record.updatedAt = date.timeIntervalSince1970
            try record.save(db)
        }
    }

    public func clearResumeData(id: String) throws {
        try database.writer.write { db in
            guard var record = try OfflineMediaRecord.fetchOne(db, key: id) else { return }
            record.resumeData = nil
            try record.save(db)
        }
    }

    public func markFailed(
        id: String,
        message: String,
        code: String? = nil,
        serverStatus: String? = nil,
        at date: Date = Date()
    ) throws {
        try database.writer.write { db in
            guard var record = try OfflineMediaRecord.fetchOne(db, key: id) else { return }
            record.state = DownloadState.failed.rawValue
            record.errorMessage = message
            if let code {
                record.errorCode = code
            }
            if let serverStatus {
                record.serverStatus = serverStatus
            }
            record.updatedAt = date.timeIntervalSince1970
            try record.save(db)
        }
    }

    public func delete(id: String) throws {
        _ = try database.writer.write { db in
            try OfflineMediaRecord.deleteOne(db, key: id)
        }
    }
}

struct OfflineMediaRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "offline_media"

    var id: String
    var name: String
    var kind: String
    var state: String
    var localPath: String?
    var totalBytes: Int64
    var downloadedBytes: Int64
    var durationSeconds: Double?
    var updatedAt: Double
    var errorMessage: String?
    var resumeData: Data?
    var jobID: String?
    var serverStatus: String?
    var jobProgress: Double?
    var expiresAt: Double?
    var errorCode: String?
    var acknowledged: Bool
    var artifactExtension: String?
    var requestedQuality: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case kind
        case state
        case localPath = "local_path"
        case totalBytes = "total_bytes"
        case downloadedBytes = "downloaded_bytes"
        case durationSeconds = "duration_seconds"
        case updatedAt = "updated_at"
        case errorMessage = "error_message"
        case resumeData = "resume_data"
        case jobID = "job_id"
        case serverStatus = "server_status"
        case jobProgress = "job_progress"
        case expiresAt = "expires_at"
        case errorCode = "error_code"
        case acknowledged
        case artifactExtension = "artifact_extension"
        case requestedQuality = "requested_quality"
    }

    init(media: OfflineMedia) {
        id = media.id
        name = media.name
        kind = media.kind.rawValue
        state = media.state.rawValue
        localPath = media.localPath
        totalBytes = media.totalBytes
        downloadedBytes = media.downloadedBytes
        durationSeconds = media.durationSeconds
        updatedAt = media.updatedAt.timeIntervalSince1970
        errorMessage = media.errorMessage
        resumeData = media.resumeData
        jobID = media.jobID
        serverStatus = media.serverStatus
        jobProgress = media.jobProgress
        expiresAt = media.expiresAt?.timeIntervalSince1970
        errorCode = media.errorCode
        acknowledged = media.acknowledged
        artifactExtension = media.artifactExtension
        requestedQuality = media.requestedQuality?.rawValue
    }

    var media: OfflineMedia? {
        guard let kind = MediaItem.Kind(rawValue: kind),
              let state = DownloadState(rawValue: state) else {
            return nil
        }
        return OfflineMedia(
            id: id,
            name: name,
            kind: kind,
            state: state,
            localPath: localPath,
            totalBytes: totalBytes,
            downloadedBytes: downloadedBytes,
            durationSeconds: durationSeconds,
            updatedAt: Date(timeIntervalSince1970: updatedAt),
            errorMessage: errorMessage,
            resumeData: resumeData,
            jobID: jobID,
            serverStatus: serverStatus,
            jobProgress: jobProgress,
            expiresAt: expiresAt.map { Date(timeIntervalSince1970: $0) },
            errorCode: errorCode,
            acknowledged: acknowledged,
            artifactExtension: artifactExtension,
            requestedQuality: requestedQuality.flatMap { DownloadQuality(rawValue: $0) }
        )
    }
}

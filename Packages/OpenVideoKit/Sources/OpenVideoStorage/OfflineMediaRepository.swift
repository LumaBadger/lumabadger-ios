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
            record.state = DownloadState.downloading.rawValue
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
            record.errorMessage = nil
            record.resumeData = nil
            record.updatedAt = date.timeIntervalSince1970
            try record.save(db)
        }
    }

    public func saveResumeData(id: String, data: Data, at date: Date = Date()) throws {
        try database.writer.write { db in
            guard var record = try OfflineMediaRecord.fetchOne(db, key: id) else { return }
            record.resumeData = data
            record.state = DownloadState.paused.rawValue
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

    public func markFailed(id: String, message: String, at date: Date = Date()) throws {
        try database.writer.write { db in
            guard var record = try OfflineMediaRecord.fetchOne(db, key: id) else { return }
            record.state = DownloadState.failed.rawValue
            record.errorMessage = message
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
            resumeData: resumeData
        )
    }
}

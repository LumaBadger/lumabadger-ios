import Foundation
import GRDB
import LumaBadgerCore

public struct BookmarkRepository: Sendable {
    private let database: AppDatabase

    public init(database: AppDatabase) {
        self.database = database
    }

    public func all() throws -> [ServerBookmark] {
        try database.writer.read { db in
            try BookmarkRecord
                .fetchAll(db, sql: "SELECT * FROM server_bookmarks ORDER BY name COLLATE NOCASE")
                .compactMap(\.bookmark)
        }
    }

    public func save(_ bookmark: ServerBookmark) throws {
        try database.writer.write { db in
            try BookmarkRecord(bookmark: bookmark).save(db)
        }
    }

    public func delete(id: UUID) throws {
        _ = try database.writer.write { db in
            try BookmarkRecord.deleteOne(db, key: id.uuidString)
        }
    }

    public func markUsed(id: UUID, at date: Date = Date()) throws {
        try database.writer.write { db in
            guard var record = try BookmarkRecord.fetchOne(db, key: id.uuidString) else { return }
            record.lastUsedAt = date.timeIntervalSince1970
            try record.save(db)
        }
    }
}

struct BookmarkRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "server_bookmarks"

    var id: String
    var name: String
    var baseURL: String
    var serverID: String?
    var deviceID: String?
    var createdAt: Double
    var lastUsedAt: Double?
    var endpointsJSON: String?
    var bonjourServiceName: String?
    var bonjourDomain: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case baseURL = "base_url"
        case serverID = "server_id"
        case deviceID = "device_id"
        case createdAt = "created_at"
        case lastUsedAt = "last_used_at"
        case endpointsJSON = "endpoints_json"
        case bonjourServiceName = "bonjour_service_name"
        case bonjourDomain = "bonjour_domain"
    }

    init(bookmark: ServerBookmark) {
        id = bookmark.id.uuidString
        name = bookmark.name
        baseURL = bookmark.baseURL.absoluteString
        serverID = bookmark.serverID
        deviceID = bookmark.deviceID
        createdAt = bookmark.createdAt.timeIntervalSince1970
        lastUsedAt = bookmark.lastUsedAt?.timeIntervalSince1970
        endpointsJSON = (try? JSONEncoder().encode(bookmark.endpoints))
            .flatMap { String(data: $0, encoding: .utf8) }
        bonjourServiceName = bookmark.bonjourServiceName
        bonjourDomain = bookmark.bonjourDomain
    }

    var bookmark: ServerBookmark? {
        guard let uuid = UUID(uuidString: id), let url = URL(string: baseURL) else { return nil }
        let endpoints = endpointsJSON
            .flatMap { $0.data(using: .utf8) }
            .flatMap { try? JSONDecoder().decode([ServerEndpoint].self, from: $0) }
            ?? []
        return ServerBookmark(
            id: uuid,
            name: name,
            baseURL: url,
            endpoints: endpoints,
            bonjourServiceName: bonjourServiceName,
            bonjourDomain: bonjourDomain,
            serverID: serverID,
            deviceID: deviceID,
            createdAt: Date(timeIntervalSince1970: createdAt),
            lastUsedAt: lastUsedAt.map(Date.init(timeIntervalSince1970:))
        )
    }
}

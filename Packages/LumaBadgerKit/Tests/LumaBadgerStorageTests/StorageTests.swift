import XCTest
import GRDB
@testable import LumaBadgerStorage
import LumaBadgerCore

final class BookmarkRepositoryTests: XCTestCase {
    private func makeDatabase() throws -> AppDatabase {
        try AppDatabase(try DatabaseQueue())
    }

    func testSaveListAndDelete() throws {
        let database = try makeDatabase()
        let repository = BookmarkRepository(database: database)

        let first = ServerBookmark(name: "Living Room", baseURL: URL(string: "http://192.168.1.20:8080")!)
        let second = ServerBookmark(
            name: "Tailscale",
            baseURL: URL(string: "https://jesse-mac.tailscale.net:8080")!
        )
        try repository.save(first)
        try repository.save(second)

        let all = try repository.all()
        XCTAssertEqual(all.map(\.name), ["Living Room", "Tailscale"])
        XCTAssertEqual(all[0].baseURL, first.baseURL)

        try repository.delete(id: first.id)
        XCTAssertEqual(try repository.all().map(\.name), ["Tailscale"])
    }

    func testSavingSameBookmarkUpdatesInPlace() throws {
        let database = try makeDatabase()
        let repository = BookmarkRepository(database: database)
        var bookmark = ServerBookmark(name: "Old", baseURL: URL(string: "http://host:8080")!)
        try repository.save(bookmark)

        bookmark.name = "New"
        try repository.save(bookmark)

        let all = try repository.all()
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all[0].name, "New")
    }

    func testServerIDRoundTrips() throws {
        let database = try makeDatabase()
        let repository = BookmarkRepository(database: database)
        let bookmark = ServerBookmark(
            name: "Home",
            baseURL: URL(string: "http://host:8080")!,
            serverID: "server-123"
        )
        try repository.save(bookmark)
        XCTAssertEqual(try repository.all().first?.serverID, "server-123")
    }

    func testDeviceIDRoundTrips() throws {
        let database = try makeDatabase()
        let repository = BookmarkRepository(database: database)
        let bookmark = ServerBookmark(
            name: "Home",
            baseURL: URL(string: "http://host:8080")!,
            deviceID: "device-123"
        )
        try repository.save(bookmark)
        XCTAssertEqual(try repository.all().first?.deviceID, "device-123")
    }

    func testMarkUsedPersistsTimestamp() throws {
        let database = try makeDatabase()
        let repository = BookmarkRepository(database: database)
        let bookmark = ServerBookmark(name: "Home", baseURL: URL(string: "http://host:8080")!)
        try repository.save(bookmark)

        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try repository.markUsed(id: bookmark.id, at: date)

        XCTAssertEqual(try repository.all().first?.lastUsedAt, date)
    }

    func testEndpointCandidatesRoundTripWithActiveAddress() throws {
        let database = try makeDatabase()
        let repository = BookmarkRepository(database: database)
        let endpoints = [
            ServerEndpoint(url: URL(string: "http://studio.local:8080")!, kind: .bonjour, label: "Studio"),
            ServerEndpoint(url: URL(string: "http://192.168.1.20:8080")!, kind: .lan),
            ServerEndpoint(url: URL(string: "https://media.example.com")!, kind: .external)
        ]
        let bookmark = ServerBookmark(
            name: "Studio",
            baseURL: endpoints[1].url,
            endpoints: endpoints,
            bonjourServiceName: "Studio",
            bonjourDomain: "local."
        )
        try repository.save(bookmark)

        let loaded = try XCTUnwrap(repository.all().first)
        XCTAssertEqual(loaded.endpoints, endpoints)
        XCTAssertEqual(loaded.baseURL, endpoints[1].url)
        XCTAssertEqual(loaded.activeEndpointID, endpoints[1].id)
        XCTAssertEqual(loaded.bonjourServiceName, "Studio")
        XCTAssertEqual(loaded.bonjourDomain, "local.")
    }

    func testLegacyBookmarkWithoutCandidatesGetsLegacyEndpoint() throws {
        let database = try makeDatabase()
        let repository = BookmarkRepository(database: database)
        let bookmark = ServerBookmark(name: "Old", baseURL: URL(string: "http://old-host:8080")!)
        try repository.save(bookmark)

        try database.writer.write { db in
            try db.execute(sql: "UPDATE server_bookmarks SET endpoints_json = NULL")
        }

        let loaded = try XCTUnwrap(repository.all().first)
        let endpoint = try XCTUnwrap(loaded.endpoints.first)
        XCTAssertEqual(loaded.endpoints.count, 1)
        XCTAssertEqual(endpoint.kind, .legacy)
        XCTAssertEqual(endpoint.url, bookmark.baseURL)
        XCTAssertEqual(loaded.activeEndpointID, endpoint.id)
    }

    func testEndpointSelectionAndRemovalKeepAddressInSync() {
        let first = ServerEndpoint(url: URL(string: "http://one.local:8080")!, kind: .bonjour)
        let second = ServerEndpoint(url: URL(string: "https://media.example.com")!, kind: .external)
        var bookmark = ServerBookmark(name: "Home", baseURL: first.url, endpoints: [first, second])

        XCTAssertTrue(bookmark.setActiveEndpoint(id: second.id))
        XCTAssertEqual(bookmark.baseURL, second.url)

        XCTAssertTrue(bookmark.removeEndpoint(id: second.id))
        XCTAssertEqual(bookmark.baseURL, first.url)
        XCTAssertEqual(bookmark.activeEndpointID, first.id)
        XCTAssertFalse(bookmark.removeEndpoint(id: first.id))
    }

    func testUpdatingEndpointAddressKeepsActiveAddressInSync() {
        let first = ServerEndpoint(url: URL(string: "http://one.local:8080")!, kind: .bonjour)
        let second = ServerEndpoint(url: URL(string: "https://media.example.com")!, kind: .external)
        var bookmark = ServerBookmark(name: "Home", baseURL: first.url, endpoints: [first, second])

        let replacement = URL(string: "https://vpn.example.com")!
        XCTAssertTrue(bookmark.updateEndpoint(id: first.id, url: replacement, label: "VPN"))
        XCTAssertEqual(bookmark.baseURL, replacement)
        XCTAssertEqual(bookmark.activeEndpoint?.url, replacement)
        XCTAssertEqual(bookmark.activeEndpoint?.kind, .manual)
        XCTAssertEqual(bookmark.activeEndpoint?.label, "VPN")
        XCTAssertTrue(bookmark.activeEndpoint?.addedByUser == true)

        XCTAssertFalse(bookmark.updateEndpoint(id: first.id, url: second.url, label: nil))
        XCTAssertEqual(bookmark.baseURL, replacement)
    }

    func testMigrationsAreIdempotent() throws {
        let queue = try DatabaseQueue()
        _ = try AppDatabase(queue)
        _ = try AppDatabase(queue)
        let tables = try queue.read { db in
            try db.tableExists("server_bookmarks")
                && db.tableExists("offline_media")
                && !db.tableExists("watch_progress")
        }
        XCTAssertTrue(tables)
    }

    func testMigrationDropsLegacyWatchProgressTable() throws {
        let queue = try DatabaseQueue()
        _ = try AppDatabase(queue)
        try queue.write { db in
            try db.create(table: "watch_progress") { table in
                table.column("server_id", .text).notNull()
                table.column("media_id", .text).notNull()
                table.column("position_seconds", .double).notNull()
                table.column("duration_seconds", .double)
                table.column("updated_at", .double).notNull()
                table.primaryKey(["server_id", "media_id"])
            }
            try db.execute(
                sql: "DELETE FROM grdb_migrations WHERE identifier = ?",
                arguments: ["v12_drop_watch_progress"]
            )
        }

        _ = try AppDatabase(queue)

        let exists = try queue.read { db in
            try db.tableExists("watch_progress")
        }
        XCTAssertFalse(exists)
    }
}

final class OfflineMediaRepositoryTests: XCTestCase {
    private func makeDatabase() throws -> AppDatabase {
        try AppDatabase(try DatabaseQueue())
    }

    func testProgressAndCompletionLifecycle() throws {
        let database = try makeDatabase()
        let repository = OfflineMediaRepository(database: database)
        let media = OfflineMedia(
            id: "media-1",
            name: "Vacation.mp4",
            kind: .video,
            state: .downloading,
            totalBytes: 1_000
        )
        try repository.save(media)
        XCTAssertEqual(try repository.find(id: media.id)?.state, .downloading)

        try repository.updateProgress(id: media.id, downloadedBytes: 400, totalBytes: 1_000)
        let partial = try XCTUnwrap(repository.find(id: media.id))
        XCTAssertEqual(partial.progress, 0.4, accuracy: 0.0001)

        try repository.markCompleted(id: media.id, localPath: "/tmp/Vacation.mp4", totalBytes: 1_000)
        let completed = try XCTUnwrap(repository.find(id: media.id))
        XCTAssertEqual(completed.state, .completed)
        XCTAssertEqual(completed.progress, 1)
        XCTAssertEqual(completed.localURL?.lastPathComponent, "Vacation.mp4")
    }

    func testPauseFailureAndDelete() throws {
        let database = try makeDatabase()
        let repository = OfflineMediaRepository(database: database)
        let media = OfflineMedia(id: "media-2", name: "Song.m4a", kind: .audio)
        try repository.save(media)

        try repository.updateState(id: media.id, state: .paused)
        XCTAssertEqual(try repository.find(id: media.id)?.state, .paused)

        try repository.markFailed(id: media.id, message: "Network lost")
        let failed = try XCTUnwrap(repository.find(id: media.id))
        XCTAssertEqual(failed.state, .failed)
        XCTAssertEqual(failed.errorMessage, "Network lost")

        try repository.delete(id: media.id)
        XCTAssertNil(try repository.find(id: media.id))
        XCTAssertTrue(try repository.all().isEmpty)
    }

    func testResumeDataRoundTripsAndClearsOnCompletion() throws {
        let database = try makeDatabase()
        let repository = OfflineMediaRepository(database: database)
        let media = OfflineMedia(id: "media-3", name: "Movie.mp4", kind: .video, state: .downloading)
        try repository.save(media)

        let resumeData = Data("partial-download".utf8)
        try repository.saveResumeData(id: media.id, data: resumeData)
        let paused = try XCTUnwrap(repository.find(id: media.id))
        XCTAssertEqual(paused.state, .paused)
        XCTAssertEqual(paused.resumeData, resumeData)

        try repository.markCompleted(id: media.id, localPath: "/tmp/Movie.mp4", totalBytes: 100)
        XCTAssertNil(try repository.find(id: media.id)?.resumeData)
    }

    func testOfflineMediaProgressWithoutTotalBytes() {
        let downloading = OfflineMedia(id: "a", name: "A", kind: .video, state: .downloading)
        XCTAssertEqual(downloading.progress, 0)

        let completed = OfflineMedia(id: "b", name: "B", kind: .video, state: .completed)
        XCTAssertEqual(completed.progress, 1)
    }
}

final class TokenStoreTests: XCTestCase {
    func testInMemoryRoundTrip() throws {
        let store = InMemoryTokenStore()
        let id = UUID()
        XCTAssertNil(try store.token(for: id))

        try store.saveToken("token-1", for: id)
        XCTAssertEqual(try store.token(for: id), "token-1")

        try store.removeToken(for: id)
        XCTAssertNil(try store.token(for: id))
    }
}

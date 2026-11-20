import XCTest
import GRDB
@testable import OpenVideoStorage
import OpenVideoCore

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

    func testMarkUsedPersistsTimestamp() throws {
        let database = try makeDatabase()
        let repository = BookmarkRepository(database: database)
        let bookmark = ServerBookmark(name: "Home", baseURL: URL(string: "http://host:8080")!)
        try repository.save(bookmark)

        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try repository.markUsed(id: bookmark.id, at: date)

        XCTAssertEqual(try repository.all().first?.lastUsedAt, date)
    }

    func testMigrationsAreIdempotent() throws {
        let queue = try DatabaseQueue()
        _ = try AppDatabase(queue)
        _ = try AppDatabase(queue)
        let tables = try queue.read { db in
            try db.tableExists("server_bookmarks") && db.tableExists("watch_progress")
        }
        XCTAssertTrue(tables)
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

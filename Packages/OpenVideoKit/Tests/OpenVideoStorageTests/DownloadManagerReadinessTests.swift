import Foundation
import XCTest
import GRDB
@testable import OpenVideoStorage
import OpenVideoCore
import OpenVideoNetwork

private final class StorageMockURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private final class ReadinessSignal: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func record() {
        lock.lock()
        count += 1
        lock.unlock()
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

final class DownloadManagerReadinessTests: XCTestCase {
    private func makeClient() -> OpenVideoAPIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StorageMockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        return OpenVideoAPIClient(
            configuration: APIConfiguration(
                baseURL: URL(string: "http://127.0.0.1:8080")!,
                token: "secret-token"
            ),
            session: session
        )
    }

    @MainActor
    func testCreateFailureWithReadinessCodeSignalsCapabilityRefresh() async throws {
        let database = try AppDatabase(try DatabaseQueue())
        let manager = DownloadManager(database: database)
        let signal = ReadinessSignal()
        manager.onConversionReadinessLost = { signal.record() }
        manager.availableCapacityProvider = { 10 * 1024 * 1024 * 1024 }

        StorageMockURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 503,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            let body = """
            {"error": {"code": "FFMPEG_UNAVAILABLE", "message": "ffmpeg is not installed", "details": null}}
            """
            return (response, Data(body.utf8))
        }
        defer { StorageMockURLProtocol.handler = nil }

        manager.updateClient(makeClient())
        let item = MediaItem(id: "media-1", name: "Clip.mkv", path: "/Clip.mkv", kind: .video)
        await manager.startConversion(item: item, quality: .p720)

        XCTAssertEqual(signal.value, 1, "lastError: \(manager.lastError ?? "nil") items: \(manager.items)")
    }

    @MainActor
    func testCreateFailureWithQueueFullCodeDoesNotSignalRefresh() async throws {
        let database = try AppDatabase(try DatabaseQueue())
        let manager = DownloadManager(database: database)
        let signal = ReadinessSignal()
        manager.onConversionReadinessLost = { signal.record() }
        manager.availableCapacityProvider = { 10 * 1024 * 1024 * 1024 }

        StorageMockURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 429,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            let body = """
            {"error": {"code": "QUEUE_FULL", "message": "Queue full", "details": null}}
            """
            return (response, Data(body.utf8))
        }
        defer { StorageMockURLProtocol.handler = nil }

        manager.updateClient(makeClient())
        let item = MediaItem(id: "media-2", name: "Other.mkv", path: "/Other.mkv", kind: .video)
        await manager.startConversion(item: item, quality: .p720)

        XCTAssertEqual(signal.value, 0)
    }
}

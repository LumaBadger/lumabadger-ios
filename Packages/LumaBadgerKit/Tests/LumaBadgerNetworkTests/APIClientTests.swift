import Foundation
import XCTest
@testable import LumaBadgerNetwork
import LumaBadgerCore

final class MockURLProtocol: URLProtocol {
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

final class ClientFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = false

    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func set() {
        lock.lock()
        storage = true
        lock.unlock()
    }
}

final class APIClientTests: XCTestCase {
    private func makeClient(
        baseURL: URL = URL(string: "http://127.0.0.1:8080")!,
        token: String? = "secret-token",
        onUnauthorized: (@Sendable () -> Void)? = nil
    ) -> LumaBadgerAPIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        return LumaBadgerAPIClient(
            configuration: APIConfiguration(
                baseURL: baseURL,
                token: token
            ),
            session: session,
            onUnauthorized: onUnauthorized
        )
    }

    private func response(for request: URLRequest, status: Int = 200, json: String) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response, Data(json.utf8))
    }

    private func bodyData(from request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }

        stream.open()
        defer { stream.close() }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }

    private func browseListingJSON(
        path: String,
        parentPath: String?,
        sourceID: String?,
        directoryID: String?,
        items: String,
        total: Int = 0,
        offset: Int = 0,
        limit: Int = 200,
        hasMore: Bool = false
    ) -> String {
        let parent = parentPath.map { "\"\($0)\"" } ?? "null"
        let source = sourceID.map { "\"\($0)\"" } ?? "null"
        let directory = directoryID.map { "\"\($0)\"" } ?? "null"
        return """
        {
          "path": "\(path)",
          "parent_path": \(parent),
          "source_id": \(source),
          "directory_id": \(directory),
          "items": [\(items)],
          "total": \(total),
          "offset": \(offset),
          "limit": \(limit),
          "has_more": \(hasMore)
        }
        """
    }

    func testBrowseBuildsPathAndDecodesListing() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/v1/browse")
            XCTAssertEqual(
                URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems,
                [URLQueryItem(name: "path", value: "/Movies")]
            )
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token")
            return self.response(
                for: request,
                json: self.browseListingJSON(
                    path: "/Movies",
                    parentPath: "/",
                    sourceID: "movies",
                    directoryID: "dir-root",
                    items: """
                    {
                      "id": "v1",
                      "name": "Trip.mp4",
                      "path": "/Movies/Trip.mp4",
                      "kind": "video",
                      "size_bytes": 1048576,
                      "modified_at": "2026-11-20T10:00:00Z"
                    },
                    {
                      "id": "f1",
                      "name": "Home Videos",
                      "path": "/Movies/Home Videos",
                      "kind": "folder",
                      "size_bytes": null,
                      "modified_at": null
                    }
                    """,
                    total: 2,
                    offset: 0,
                    limit: 200,
                    hasMore: false
                )
            )
        }

        let listing = try await makeClient().browse(path: "/Movies")
        XCTAssertEqual(listing.path, "/Movies")
        XCTAssertEqual(listing.parentPath, "/")
        XCTAssertEqual(listing.sourceID, "movies")
        XCTAssertEqual(listing.directoryID, "dir-root")
        XCTAssertEqual(listing.items.count, 2)
        XCTAssertEqual(listing.items[0].kind, .video)
        XCTAssertEqual(listing.items[0].sizeBytes, 1_048_576)
        XCTAssertNotNil(listing.items[0].modifiedAt)
        XCTAssertEqual(listing.items[1].kind, .folder)
        XCTAssertEqual(listing.total, 2)
        XCTAssertEqual(listing.limit, 200)
        XCTAssertFalse(listing.hasMore)
    }

    func testBrowseRejectsNullLimit() async {
        MockURLProtocol.handler = { request in
            let listing = self.browseListingJSON(
                path: "/Movies",
                parentPath: "/",
                sourceID: "movies",
                directoryID: "dir-root",
                items: """
                {"id": "v1", "name": "Trip.mp4", "path": "/Movies/Trip.mp4", "kind": "video", "size_bytes": 1, "modified_at": null}
                """
            )
            .replacingOccurrences(of: "\"limit\": 200,", with: "\"limit\": null,")
            return self.response(for: request, json: listing)
        }

        do {
            _ = try await makeClient().browse(path: "/Movies")
            XCTFail("Expected null limit to fail decoding")
        } catch let error as APIError {
            guard case .decodingFailed = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testPairSendsPINAndDecodesToken() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/api/v1/auth/pair")
            let body = try XCTUnwrap(self.bodyData(from: request))
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: String])
            XCTAssertEqual(object["pin"], "482913")
            XCTAssertEqual(object["device_name"], "Test iPhone")
            return self.response(
                for: request,
                status: 201,
                json: """
                {
                  "server_id": "server-pair-1",
                  "id": "d1",
                  "device_name": "Test iPhone",
                  "client_token": "abc123",
                  "paired_at": 1700000000
                }
                """
            )
        }

        let response = try await makeClient(token: nil).pair(pin: "482913", deviceName: "Test iPhone")
        XCTAssertEqual(response.clientToken, "abc123")
        XCTAssertEqual(response.id, "d1")
        XCTAssertEqual(response.deviceName, "Test iPhone")
        XCTAssertEqual(response.pairedAt.timeIntervalSince1970, 1_700_000_000)
        XCTAssertEqual(response.serverID, "server-pair-1")
    }

    func testPairDecodesResponseWithoutServerIdentity() async throws {
        MockURLProtocol.handler = { request in
            self.response(
                for: request,
                status: 201,
                json: """
                {
                  "id": "d1",
                  "device_name": "Test iPhone",
                  "client_token": "abc123",
                  "paired_at": 1700000000
                }
                """
            )
        }

        let response = try await makeClient(token: nil).pair(pin: "482913", deviceName: "Test iPhone")
        XCTAssertNil(response.serverID)
    }

    func testPairedDevicesDecodeAndRevoke() async throws {
        var requestedPaths: [String] = []
        MockURLProtocol.handler = { request in
            requestedPaths.append("\(request.httpMethod ?? "") \(request.url?.path ?? "")")
            if request.httpMethod == "DELETE" {
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 204,
                    httpVersion: nil,
                    headerFields: nil
                )!
                return (response, Data())
            }
            return self.response(for: request, json: """
            [
              {
                "id": "d1",
                "device_name": "Living Room iPad",
                "paired_at": 1700000000,
                "last_seen_at": 1700000100
              }
            ]
            """)
        }

        let client = makeClient()
        let devices = try await client.pairedDevices()
        XCTAssertEqual(devices.count, 1)
        XCTAssertEqual(devices[0].deviceName, "Living Room iPad")
        XCTAssertEqual(devices[0].pairedAt.timeIntervalSince1970, 1_700_000_000)
        XCTAssertEqual(devices[0].lastSeenAt.timeIntervalSince1970, 1_700_000_100)

        try await client.revokeDevice(id: "d1")
        XCTAssertEqual(requestedPaths, ["GET /api/v1/auth/devices", "DELETE /api/v1/auth/devices/d1"])
    }

    func testIssuePairingPinDecodesResponse() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/api/v1/auth/pin")
            return self.response(for: request, json: """
            {
              "server_id": "server-pin-1",
              "pin": "482913",
              "expires_at": 1700000300,
              "expires_in_seconds": 300
            }
            """)
        }

        let pin = try await makeClient().issuePairingPin()
        XCTAssertEqual(pin.pin, "482913")
        XCTAssertEqual(pin.expiresAt, 1_700_000_300)
        XCTAssertEqual(pin.expiresInSeconds, 300)
        XCTAssertEqual(pin.serverID, "server-pin-1")
    }

    func testIssuePairingPinDecodesResponseWithoutServerIdentity() async throws {
        MockURLProtocol.handler = { request in
            self.response(for: request, json: """
            {
              "pin": "482913",
              "expires_at": 1700000300,
              "expires_in_seconds": 300
            }
            """)
        }

        let pin = try await makeClient().issuePairingPin()
        XCTAssertNil(pin.serverID)
    }

    func testServerInfoDecodesIdentityAndCapabilities() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.path, "/api/v1/server/info")
            return self.response(for: request, json: """
            {
              "name": "Living Room",
              "server_id": "server-info-1",
              "version": "2.4.0",
              "pairing_required": true,
              "pairing_available": false,
              "capability_version": 4,
              "capabilities": ["source_browsing", "hls_transcoding", "device_pairing"],
              "audio_capabilities": {"containers": [], "codecs": []}
            }
            """)
        }

        let info = try await makeClient().serverInfo()
        XCTAssertEqual(info.serverID, "server-info-1")
        XCTAssertEqual(info.name, "Living Room")
        XCTAssertEqual(info.version, "2.4.0")
        XCTAssertEqual(info.pairingRequired, true)
        XCTAssertEqual(info.pairingAvailable, false)
        XCTAssertEqual(info.capabilityVersion, 4)
        XCTAssertEqual(info.capabilities, ["source_browsing", "hls_transcoding", "device_pairing"])
        XCTAssertTrue(info.supports(.sourceBrowsing))
        XCTAssertTrue(info.supports(.hlsTranscoding))
        XCTAssertFalse(info.supports(.qualitySelection))
        XCTAssertFalse(info.supports(.imageBrowsing))
    }

    func testExplicitQualityCapabilitiesRequireVersion6() {
        func server(version: Int, capabilities: [String]) -> ServerInfo {
            ServerInfo(
                serverID: "server-1",
                name: "Server",
                version: "1.0.0",
                pairingRequired: false,
                pairingAvailable: false,
                capabilityVersion: version,
                capabilities: capabilities
            )
        }

        let version5 = server(
            version: 5,
            capabilities: [
                "quality_selection",
                "download_jobs",
                "download_quality_renditions"
            ]
        )
        XCTAssertFalse(version5.supportsExplicitStreamingQuality)
        XCTAssertFalse(version5.supportsDownloadQualityRenditions)

        let version6WithoutRenditions = server(
            version: 6,
            capabilities: ["quality_selection", "download_jobs"]
        )
        XCTAssertTrue(version6WithoutRenditions.supportsExplicitStreamingQuality)
        XCTAssertFalse(version6WithoutRenditions.supportsDownloadQualityRenditions)

        let version6 = server(
            version: 6,
            capabilities: [
                "quality_selection",
                "download_jobs",
                "download_quality_renditions"
            ]
        )
        XCTAssertTrue(version6.supportsExplicitStreamingQuality)
        XCTAssertTrue(version6.supportsDownloadQualityRenditions)

        let version6WithoutDownloadJobs = server(
            version: 6,
            capabilities: ["quality_selection", "download_quality_renditions"]
        )
        XCTAssertFalse(version6WithoutDownloadJobs.supportsDownloadQualityRenditions)
    }

    func testServerEndpointsDecodeAndMapKinds() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.path, "/api/v1/server/endpoints")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token")
            return self.response(for: request, json: """
            {
              "server_id": "server-123",
              "endpoints": [
                {"url": "http://studio.local:8080", "kind": "bonjour", "label": "Studio"},
                {"url": "http://192.168.1.20:8080", "kind": "lan", "label": "LAN"},
                {"url": "https://media.example.com", "kind": "external", "label": "External"}
              ]
            }
            """)
        }

        let response = try await makeClient(token: "secret-token").serverEndpoints()
        XCTAssertEqual(response.serverID, "server-123")
        XCTAssertEqual(response.endpoints.count, 3)

        let endpoints = response.endpoints.compactMap { $0.model() }
        XCTAssertEqual(endpoints[0].kind, .bonjour)
        XCTAssertEqual(endpoints[0].label, "Studio")
        XCTAssertEqual(endpoints[1].kind, .lan)
        XCTAssertEqual(endpoints[2].kind, .external)
    }

    func testServerInfoDecodesAudioCapabilities() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/v1/server/info")
            return self.response(for: request, json: """
            {
              "name": "Living Room",
              "server_id": "server-1",
              "version": "2.4.0",
              "pairing_required": true,
              "pairing_available": true,
              "capability_version": 4,
              "capabilities": ["audio_artwork", "audio_playback", "direct_play", "audio_direct_play"],
              "audio_capabilities": {
                "containers": ["aac", "adts", "aif", "aiff", "caf", "m4a", "mp3", "wav"],
                "codecs": [
                  "aac", "alac", "mp3",
                  "pcm_s16be", "pcm_s24be", "pcm_s32be", "pcm_f32be",
                  "pcm_s16le", "pcm_s24le", "pcm_s32le", "pcm_f32le"
                ]
              }
            }
            """)
        }

        let info = try await makeClient().serverInfo()
        XCTAssertEqual(info.capabilityVersion, 4)
        XCTAssertEqual(info.audioCapabilities.containers.contains("caf"), true)
        XCTAssertTrue(info.supportsAudio(container: "m4a", codec: "alac"))
        XCTAssertTrue(info.supportsAudio(container: "aif"))
        XCTAssertTrue(info.supportsAudio(container: "aiff"))
        XCTAssertTrue(info.supportsAudio(container: "adts", codec: "aac"))
        XCTAssertFalse(info.supportsAudio(container: "flac"))
    }

    func testAudioCapabilitiesMatchContainerAliasesAndPCMWildcard() {
        let aliases = AudioCapabilities(containers: ["adts", "aif"], codecs: [])
        XCTAssertTrue(aliases.supportsContainer("aac"))
        XCTAssertTrue(aliases.supportsContainer("aiff"))
        XCTAssertFalse(aliases.supportsContainer("m4a"))

        let pcm = AudioCapabilities(containers: [], codecs: ["pcm"])
        XCTAssertTrue(pcm.supportsCodec("pcm_s16be"))
        XCTAssertTrue(pcm.supportsCodec("pcm_f32be"))
        XCTAssertFalse(pcm.supportsCodec("aac"))
    }

    func testSourcesAndDirectoryBrowsing() async throws {
        var requested: [String] = []
        MockURLProtocol.handler = { request in
            requested.append("\(request.httpMethod ?? "") \(request.url?.path ?? "")")
            if request.url?.path == "/api/v1/sources" {
                return self.response(for: request, json: """
                [{"id": "movies", "name": "Movies", "read_only": false}]
                """)
            }
            if request.url?.path == "/api/v1/sources/movies/browse" {
                return self.response(
                    for: request,
                    json: self.browseListingJSON(
                        path: "/",
                        parentPath: nil,
                        sourceID: "movies",
                        directoryID: "root-dir",
                        items: """
                        {
                          "id": "dir-1",
                          "name": "Sci-Fi",
                          "path": "/Sci-Fi",
                          "kind": "folder",
                          "size_bytes": null,
                          "modified_at": null
                        },
                        {
                          "id": "media-1",
                          "name": "Arrival.mkv",
                          "path": "/Arrival.mkv",
                          "kind": "video",
                          "size_bytes": 900,
                          "modified_at": "2023-11-14T22:15:00Z"
                        }
                        """,
                        total: 2
                    )
                )
            }
            XCTAssertEqual(
                URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems,
                [URLQueryItem(name: "limit", value: "50"), URLQueryItem(name: "offset", value: "0")]
            )
            return self.response(
                for: request,
                json: self.browseListingJSON(
                    path: "/Sci-Fi",
                    parentPath: "/",
                    sourceID: "movies",
                    directoryID: "dir-1",
                    items: ""
                )
            )
        }

        let client = makeClient()
        let sources = try await client.sources()
        XCTAssertEqual(sources, [MediaSource(id: "movies", name: "Movies", readOnly: false)])

        let root = try await client.browseSource(sourceID: "movies")
        XCTAssertEqual(root.directoryID, "root-dir")
        XCTAssertEqual(root.items.count, 2)
        XCTAssertEqual(root.items[0].kind, .folder)
        XCTAssertEqual(root.items[1].kind, .video)
        XCTAssertEqual(root.items[1].sizeBytes, 900)

        let child = try await client.browseDirectory(directoryID: "dir-1", limit: 50, offset: 0)
        XCTAssertEqual(child.directoryID, "dir-1")
        XCTAssertTrue(child.items.isEmpty)
        XCTAssertEqual(requested, [
            "GET /api/v1/sources",
            "GET /api/v1/sources/movies/browse",
            "GET /api/v1/browse/dir-1",
        ])
    }

    func testUnauthorizedErrorSurfacesServerEnvelope() async {
        MockURLProtocol.handler = { request in
            self.response(
                for: request,
                status: 401,
                json: """
                {"error": {"code": "unauthorized", "message": "Invalid PIN", "details": null}}
                """
            )
        }

        do {
            _ = try await makeClient(token: nil).pair(pin: "000000", deviceName: "Test")
            XCTFail("Expected pairing to fail")
        } catch let error as APIError {
            XCTAssertEqual(
                error,
                .http(status: 401, code: "unauthorized", message: "Invalid PIN", details: nil, retryAfter: nil)
            )
            XCTAssertTrue(error.isUnauthorized)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testUnauthorizedEnvelopeInvokesHook() async {
        let flag = ClientFlag()
        MockURLProtocol.handler = { request in
            self.response(
                for: request,
                status: 401,
                json: """
                {"error": {"code": "unauthorized", "message": "Pairing token expired", "details": null}}
                """
            )
        }

        do {
            _ = try await makeClient(onUnauthorized: { flag.set() }).sources()
            XCTFail("Expected request to fail")
        } catch let error as APIError {
            XCTAssertEqual(
                error,
                .http(status: 401, code: "unauthorized", message: "Pairing token expired", details: nil, retryAfter: nil)
            )
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertTrue(flag.value)
    }

    func testValidationErrorDecodesDetails() async {
        MockURLProtocol.handler = { request in
            self.response(
                for: request,
                status: 422,
                json: """
                {
                  "error": {
                    "code": "validation_error",
                    "message": "Request validation failed",
                    "details": [
                      {"loc": ["body", "media_id"], "msg": "Field required", "type": "missing"}
                    ]
                  }
                }
                """
            )
        }

        do {
            _ = try await makeClient().createPlaybackSession(mediaID: "v1")
            XCTFail("Expected request to fail")
        } catch let error as APIError {
            XCTAssertEqual(error.statusCode, 422)
            XCTAssertEqual(error.code, "validation_error")
            guard case let .http(_, _, _, details, _) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(
                details,
                [ValidationIssue(loc: ["body", "media_id"], msg: "Field required", type: "missing")]
            )
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testSubtitleAndImageURLs() async throws {
        let client = makeClient()
        let subtitleURL = try XCTUnwrap(client.subtitleURL(mediaID: "media-1", trackID: "track-2"))
        XCTAssertEqual(subtitleURL.path, "/api/v1/subtitles/media-1/track-2.vtt")

        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/v1/media/media-1/download")
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "image/jpeg"]
            )!
            return (response, Data([0xFF, 0xD8, 0xFF]))
        }
        let data = try await client.imageData(mediaID: "media-1")
        XCTAssertEqual(data, Data([0xFF, 0xD8, 0xFF]))
    }

    func testPlaybackSessionRequestAndHLSDecoding() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/api/v1/playback/session")
            let body = try XCTUnwrap(self.bodyData(from: request))
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            XCTAssertEqual(object["media_id"] as? String, "v1")
            XCTAssertEqual(object["start_seconds"] as? Double, 0)
            let capabilities = try XCTUnwrap(object["client_capabilities"] as? [String: [String]])
            XCTAssertTrue(capabilities["video_codecs"]?.contains("h264") == true)
            XCTAssertTrue(capabilities["audio_codecs"]?.contains("aac") == true)
            XCTAssertTrue(capabilities["audio_codecs"]?.contains("alac") == true)
            XCTAssertTrue(capabilities["audio_codecs"]?.contains("mp3") == true)
            XCTAssertTrue(capabilities["audio_codecs"]?.contains("pcm") == true)
            XCTAssertTrue(capabilities["containers"]?.contains("mp4") == true)
            XCTAssertTrue(capabilities["containers"]?.contains("caf") == true)
            XCTAssertTrue(capabilities["containers"]?.contains("aiff") == true)
            XCTAssertTrue(capabilities["containers"]?.contains("aif") == true)
            XCTAssertTrue(capabilities["containers"]?.contains("aac") == true)
            XCTAssertTrue(capabilities["containers"]?.contains("adts") == true)
            XCTAssertFalse(capabilities["containers"]?.contains("flac") == true)
            XCTAssertFalse(capabilities["audio_codecs"]?.contains("flac") == true)
            XCTAssertFalse(capabilities["audio_codecs"]?.contains("opus") == true)
            return self.response(
                for: request,
                status: 201,
                json: """
                {
                  "mode": "hls",
                  "session_id": "s1",
                  "playlist_url": "http://127.0.0.1:8080/stream/v1/master.m3u8",
                  "video_encoder": "libx264",
                  "remux": false,
                  "audio_only": false,
                  "start_seconds": 0,
                  "duration_seconds": 1800.0,
                  "resume_position_seconds": 120.0,
                  "subtitle_tracks": [
                    {
                      "id": "en",
                      "kind": "embedded",
                      "language": "en",
                      "label": "English",
                      "codec": "subrip",
                      "url": "http://127.0.0.1:8080/sub/v1.en.vtt"
                    }
                  ]
                }
                """
            )
        }

        let session = try await makeClient().createPlaybackSession(mediaID: "v1")
        XCTAssertEqual(session.mode, .hls)
        XCTAssertEqual(session.sessionID, "s1")
        XCTAssertEqual(session.videoEncoder, "libx264")
        XCTAssertEqual(session.subtitles.count, 1)
        XCTAssertEqual(session.subtitles[0].label, "English")
        XCTAssertEqual(session.subtitles[0].language, "en")
        XCTAssertEqual(session.resumePositionSeconds, 120)
        XCTAssertEqual(session.durationSeconds, 1800)
    }

    func testPlaybackSessionWithQualityRequestsHLSWithoutCapabilities() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/api/v1/playback/session")
            let body = try XCTUnwrap(self.bodyData(from: request))
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            XCTAssertEqual(object["media_id"] as? String, "v1")
            XCTAssertEqual(object["quality"] as? String, "high")
            XCTAssertNil(object["client_capabilities"])
            return self.response(
                for: request,
                status: 201,
                json: """
                {
                  "mode": "hls",
                  "session_id": "q1",
                  "playlist_url": "/api/v1/playback/q1/master.m3u8",
                  "video_encoder": "libx264",
                  "remux": false,
                  "audio_only": false,
                  "start_seconds": 0,
                  "duration_seconds": 1800.0,
                  "resume_position_seconds": 0,
                  "subtitle_tracks": []
                }
                """
            )
        }

        let session = try await makeClient().createPlaybackSession(mediaID: "v1", quality: "high")
        XCTAssertEqual(session.mode, .hls)
        XCTAssertEqual(session.sessionID, "q1")
    }

    func testPlaybackSessionDecodesEmbeddedAndSidecarTracks() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/v1/playback/session")
            return self.response(
                for: request,
                status: 201,
                json: #"""
                {
                  "mode": "hls",
                  "session_id": "s2",
                  "playlist_url": "/api/v1/playback/s2/master.m3u8",
                  "video_encoder": "libx264",
                  "remux": true,
                  "audio_only": false,
                  "start_seconds": 0,
                  "duration_seconds": null,
                  "resume_position_seconds": 0,
                  "subtitle_tracks": [
                    {
                      "id": "4",
                      "kind": "embedded",
                      "language": "eng",
                      "label": "English",
                      "codec": "subrip",
                      "url": "/api/v1/subtitles/media-1/4.vtt"
                    },
                    {
                      "id": "sidecar:0",
                      "kind": "sidecar",
                      "language": "eng",
                      "label": "Movie.eng",
                      "codec": "srt",
                      "url": "/api/v1/subtitles/media-1/sidecar/0.vtt"
                    }
                  ]
                }
                """#
            )
        }

        let session = try await makeClient().createPlaybackSession(mediaID: "media-1")
        XCTAssertEqual(session.subtitles.map(\.id), ["4", "sidecar:0"])
        XCTAssertEqual(session.subtitles.map(\.kind), [.embedded, .sidecar])
        XCTAssertEqual(session.subtitles.map(\.codec), ["subrip", "srt"])
        XCTAssertNil(session.durationSeconds)
        XCTAssertEqual(
            session.subtitles[1].url.absoluteString,
            "http://127.0.0.1:8080/api/v1/subtitles/media-1/sidecar/0.vtt"
        )
    }

    func testDirectPlaybackSessionDecodesStreamURL() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/api/v1/playback/session")
            return self.response(
                for: request,
                status: 201,
                json: #"""
                {
                  "mode": "direct",
                  "stream_url": "/api/v1/media/v1/stream",
                  "duration_seconds": null,
                  "resume_position_seconds": 0,
                  "subtitle_tracks": []
                }
                """#
            )
        }

        let session = try await makeClient().createPlaybackSession(mediaID: "v1")
        XCTAssertEqual(session.mediaID, "v1")
        XCTAssertEqual(session.mode, .direct)
        XCTAssertEqual(session.url.absoluteString, "http://127.0.0.1:8080/api/v1/media/v1/stream")
        XCTAssertTrue(session.subtitles.isEmpty)
        XCTAssertNil(session.durationSeconds)
    }

    func testAudioOnlyHLSFallbackSessionDecodes() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/v1/playback/session")
            return self.response(
                for: request,
                status: 201,
                json: #"""
                {
                  "mode": "hls",
                  "session_id": "a1",
                  "playlist_url": "/api/v1/playback/a1/master.m3u8",
                  "video_encoder": "copy",
                  "remux": false,
                  "audio_only": true,
                  "start_seconds": 0,
                  "duration_seconds": 120,
                  "resume_position_seconds": 0,
                  "subtitle_tracks": []
                }
                """#
            )
        }

        let session = try await makeClient().createPlaybackSession(mediaID: "audio-1")
        XCTAssertEqual(session.mode, .hls)
        XCTAssertEqual(session.sessionID, "a1")
        XCTAssertTrue(session.audioOnly)
        XCTAssertEqual(
            session.url.absoluteString,
            "http://127.0.0.1:8080/api/v1/playback/a1/master.m3u8"
        )
    }

    func testHLSTargetDurationReadsMediaPlaylist() async {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.path, "/stream/v1/media.m3u8")
            XCTAssertEqual(
                request.value(forHTTPHeaderField: "Authorization"),
                "Bearer secret-token"
            )
            return self.response(
                for: request,
                json: """
                #EXTM3U
                #EXT-X-VERSION:3
                #EXT-X-TARGETDURATION:10
                #EXTINF:4.0,
                segment0.ts
                #EXT-X-ENDLIST
                """
            )
        }

        let url = URL(string: "http://127.0.0.1:8080/stream/v1/media.m3u8")!
        let duration = await makeClient().hlsTargetDuration(for: url)
        XCTAssertEqual(duration, 10)
    }

    func testHLSTargetDurationFollowsMasterPlaylistVariant() async {
        MockURLProtocol.handler = { request in
            switch request.url?.path {
            case "/stream/v1/master.m3u8":
                return self.response(
                    for: request,
                    json: """
                    #EXTM3U
                    #EXT-X-STREAM-INF:BANDWIDTH=2000000,RESOLUTION=1280x720
                    media.m3u8
                    """
                )
            case "/stream/v1/media.m3u8":
                return self.response(
                    for: request,
                    json: """
                    #EXTM3U
                    #EXT-X-TARGETDURATION:12
                    #EXTINF:4.0,
                    segment0.ts
                    """
                )
            default:
                XCTFail("Unexpected playlist request: \(request.url?.absoluteString ?? "nil")")
                return self.response(for: request, status: 404, json: "{}")
            }
        }

        let url = URL(string: "http://127.0.0.1:8080/stream/v1/master.m3u8")!
        let duration = await makeClient().hlsTargetDuration(for: url)
        XCTAssertEqual(duration, 12)
    }

    func testHLSTargetDurationReturnsNilWhenPlaylistCannotBeRead() async {
        MockURLProtocol.handler = { _ in
            throw URLError(.notConnectedToInternet)
        }

        let url = URL(string: "http://127.0.0.1:8080/stream/v1/media.m3u8")!
        let duration = await makeClient().hlsTargetDuration(for: url)
        XCTAssertNil(duration)
    }

    func testMediaDetailsDecodesProbeStreams() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.path, "/api/v1/media/v1")
            return self.response(for: request, json: """
            {
              "format_name": "mov,mp4,m4a",
              "duration_seconds": 42.5,
              "streams": [
                {
                  "index": 0,
                  "codec_type": "video",
                  "codec_name": "h264",
                  "width": 1920,
                  "height": 1080,
                  "sample_aspect_ratio": "1:1",
                  "display_aspect_ratio": "16:9",
                  "aspect_ratio": 1.7777778,
                  "rotation_degrees": 0,
                  "sample_rate": null,
                  "channels": null,
                  "channel_layout": null,
                  "language": null,
                  "title": null,
                  "attached_pic": false
                },
                {
                  "index": 1,
                  "codec_type": "audio",
                  "codec_name": "aac",
                  "width": null,
                  "height": null,
                  "sample_aspect_ratio": null,
                  "display_aspect_ratio": null,
                  "aspect_ratio": null,
                  "rotation_degrees": 0,
                  "sample_rate": 48000,
                  "channels": 2,
                  "channel_layout": "stereo",
                  "language": "eng",
                  "title": null,
                  "attached_pic": false
                }
              ]
            }
            """)
        }

        let details = try await makeClient().mediaDetails(mediaID: "v1")
        XCTAssertEqual(details.durationSeconds, 42.5)
        XCTAssertEqual(details.videoStream?.codecName, "h264")
        XCTAssertEqual(details.videoStream?.rotationDegrees, 0)
        XCTAssertEqual(details.audioStreams.count, 1)
        XCTAssertEqual(details.audioStreams[0].sampleRate, 48000)
        XCTAssertEqual(details.displayAspectRatio ?? 0, 1.7777778, accuracy: 0.0001)
    }

    func testEndPlaybackSessionDeletesSession() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "DELETE")
            XCTAssertEqual(request.url?.path, "/api/v1/playback/s1")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token")
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 204,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data())
        }

        try await makeClient().endPlaybackSession(sessionID: "s1")
    }

    func testHistoryListingDecodesResponseShape() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.path, "/api/v1/history")
            return self.response(for: request, json: """
            {
              "items": [
                {
                  "media_id": "m1",
                  "name": "Movie",
                  "kind": "video",
                  "available": true,
                  "position_seconds": 42.0,
                  "duration_seconds": 1800.0,
                  "updated_at": "2026-11-20T10:00:00Z"
                },
                {
                  "media_id": "m2",
                  "name": null,
                  "kind": "other",
                  "available": false,
                  "position_seconds": 10.0,
                  "duration_seconds": 0,
                  "updated_at": "2026-11-20T10:00:00Z"
                }
              ],
              "total": 2,
              "offset": 0,
              "limit": 200,
              "has_more": false
            }
            """)
        }

        let entries = try await makeClient().history()
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].mediaID, "m1")
        XCTAssertEqual(entries[0].name, "Movie")
        XCTAssertEqual(entries[0].kind, .video)
        XCTAssertTrue(entries[0].available)
        XCTAssertEqual(entries[0].positionSeconds, 42)
        XCTAssertEqual(entries[0].durationSeconds, 1800)
        XCTAssertNil(entries[1].name)
        XCTAssertEqual(entries[1].kind, .other)
        XCTAssertFalse(entries[1].available)
    }

    func testThumbnailRequestUsesJPGExtension() throws {
        let request = try makeClient().thumbnailRequest(mediaID: "abc123")

        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.path, "/api/v1/thumbnails/abc123.jpg")
        XCTAssertNil(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.query)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token")
    }

    func testHistoryUpdateUsesPutAndDecodesProgress() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "PUT")
            XCTAssertEqual(request.url?.path, "/api/v1/history/v1")
            let body = try XCTUnwrap(self.bodyData(from: request))
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Double])
            XCTAssertEqual(object["position_seconds"], 45)
            XCTAssertEqual(object["duration_seconds"], 600)
            return self.response(for: request, json: """
            {
              "media_id": "v1",
              "position_seconds": 45.0,
              "duration_seconds": 600.0,
              "completed": false,
              "updated_at": "2026-11-20T10:00:00Z"
            }
            """)
        }

        let progress = try await makeClient().updateHistory(mediaID: "v1", position: 45, duration: 600)
        XCTAssertEqual(progress.mediaID, "v1")
        XCTAssertEqual(progress.positionSeconds, 45)
        XCTAssertEqual(progress.durationSeconds, 600)
        XCTAssertFalse(progress.completed)
    }

    func testDeleteHistoryEntryUsesDelete() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "DELETE")
            XCTAssertEqual(request.url?.path, "/api/v1/history/v1")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token")
            let response = HTTPURLResponse(url: request.url!, statusCode: 204, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }

        try await makeClient().deleteHistoryEntry(mediaID: "v1")
    }

    func testClearHistoryUsesCollectionDelete() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "DELETE")
            XCTAssertEqual(request.url?.path, "/api/v1/history")
            let response = HTTPURLResponse(url: request.url!, statusCode: 204, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }

        try await makeClient().clearHistory()
    }

    func testMalformedJSONThrowsDecodingError() async {
        MockURLProtocol.handler = { request in
            self.response(for: request, json: #"{"unexpected":true}"#)
        }
        do {
            _ = try await makeClient().serverInfo()
            XCTFail("Expected decoding failure")
        } catch let error as APIError {
            guard case .decodingFailed = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testTransportFailureWrapsURLError() async {
        MockURLProtocol.handler = { _ in throw URLError(.cannotConnectToHost) }
        do {
            _ = try await makeClient().serverInfo()
            XCTFail("Expected transport failure")
        } catch let error as APIError {
            guard case .transport = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testForbiddenIsDistinctFromUnauthorized() async {
        let flag = ClientFlag()
        MockURLProtocol.handler = { request in
            self.response(
                for: request,
                status: 403,
                json: """
                {"error": {"code": "remote_access_disabled", "message": "Remote access is disabled", "details": null}}
                """
            )
        }

        do {
            _ = try await makeClient(onUnauthorized: { flag.set() }).sources()
            XCTFail("Expected forbiddden response")
        } catch let error as APIError {
            XCTAssertEqual(error.statusCode, 403)
            XCTAssertFalse(error.isUnauthorized)
            XCTAssertFalse(flag.value)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testPlaybackSessionStatusDecodesContract() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/v1/playback/session-1")
            XCTAssertEqual(request.httpMethod, "GET")
            return self.response(
                for: request,
                json: """
                {
                  "session_id": "session-1",
                  "state": "transcoding",
                  "start_seconds": 0,
                  "produced_seconds": 84.5,
                  "target_duration": 4,
                  "endlist": false,
                  "expires_in_seconds": 12.5,
                  "error": null
                }
                """
            )
        }

        let status = try await makeClient().playbackSessionStatus(sessionID: "session-1")
        XCTAssertEqual(status.sessionID, "session-1")
        XCTAssertEqual(status.state, .transcoding)
        XCTAssertEqual(status.startSeconds, 0)
        XCTAssertEqual(status.producedSeconds, 84.5)
        XCTAssertEqual(status.targetDuration, 4)
        XCTAssertFalse(status.endlist)
        XCTAssertEqual(status.expiresInSeconds, 12.5)
        XCTAssertNil(status.error)
    }

    func testPlaybackSessionStatus404SurfacesExpiry() async {
        MockURLProtocol.handler = { request in
            self.response(
                for: request,
                status: 404,
                json: """
                {"error": {"code": "not_found", "message": "Session not found", "details": null}}
                """
            )
        }
        do {
            _ = try await makeClient().playbackSessionStatus(sessionID: "gone")
            XCTFail("Expected 404 to fail")
        } catch let error as APIError {
            XCTAssertTrue(error.isNotFound)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testHTTPErrorRetainsNumericRetryAfter() async {
        MockURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 429,
                httpVersion: "HTTP/1.1",
                headerFields: ["Retry-After": "12", "Content-Type": "application/json"]
            )!
            return (
                response,
                Data(#"{"error":{"code":"queue_full","message":"Busy","details":null}}"#.utf8)
            )
        }
        do {
            _ = try await makeClient().createPlaybackSession(mediaID: "v1")
            XCTFail("Expected 429 to fail")
        } catch let error as APIError {
            XCTAssertEqual(error.statusCode, 429)
            XCTAssertEqual(error.retryAfter ?? -1, 12, accuracy: 0.0001)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testHTTPErrorRetainsDateRetryAfter() async {
        MockURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 429,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "Retry-After": "Wed, 21 Oct 2037 07:28:00 GMT",
                    "Content-Type": "application/json"
                ]
            )!
            return (
                response,
                Data(#"{"error":{"code":"queue_full","message":"Busy","details":null}}"#.utf8)
            )
        }
        do {
            _ = try await makeClient().createPlaybackSession(mediaID: "v1")
            XCTFail("Expected 429 to fail")
        } catch let error as APIError {
            XCTAssertEqual(error.statusCode, 429)
            XCTAssertGreaterThan(error.retryAfter ?? -1, 0)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}

extension APIClientTests {
    func testProxyPrefixAppliesToPlaybackAndDownloads() async throws {
        let prefix = "https://media.example.org/library/lumabadger"
        let client = makeClient(baseURL: URL(string: prefix + "/")!)
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.absoluteString, prefix + "/api/v1/playback/session")
            return self.response(for: request, status: 201, json: #"""
            {"mode":"hls","session_id":"s","playlist_url":"/api/v1/playback/s/master.m3u8",
             "video_encoder":"copy","remux":true,"audio_only":false,"start_seconds":0,
             "duration_seconds":120,"resume_position_seconds":0,
             "subtitle_tracks":[{"id":"sidecar:0","kind":"sidecar","language":null,
             "label":"English","codec":"srt","url":"/api/v1/subtitles/m/sidecar/0.vtt"}]}
            """#)
        }
        let session = try await client.createPlaybackSession(mediaID: "m")
        XCTAssertEqual(session.url.absoluteString, prefix + "/api/v1/playback/s/master.m3u8")
        XCTAssertEqual(session.subtitles.first?.url.absoluteString, prefix + "/api/v1/subtitles/m/sidecar/0.vtt")
        XCTAssertEqual(try client.downloadRequest(mediaID: "m").url?.absoluteString, prefix + "/api/v1/media/m/download")
        XCTAssertEqual(try client.downloadJobFileRequest(id: "j").url?.absoluteString, prefix + "/api/v1/downloads/j/file")
        let noSlash = makeClient(baseURL: URL(string: prefix)!)
        XCTAssertEqual(noSlash.absoluteURL(from: URL(string: "/api/v1/media/m/stream")!).absoluteString,
                       prefix + "/api/v1/media/m/stream")
    }

    func testHistoryIncludesOlderPagesAndFindsResumePosition() async throws {
        MockURLProtocol.handler = { request in
            let offset = request.url?.query == "offset=200" ? 200 : 0
            let count = offset == 0 ? 200 : 1
            let items = (offset..<(offset + count)).map { index in
                """
                {"media_id":"m\(index)","name":null,"kind":"video","available":true,
                "position_seconds":42,"duration_seconds":1800,"updated_at":"2026-11-20T10:00:00Z"}
                """
            }
            return self.response(for: request, json: """
            {"items":[\(items.joined(separator: ","))],"total":201,"offset":\(offset),
            "limit":200,"has_more":\(offset == 0)}
            """)
        }
        let entries = try await makeClient().watchHistory()
        XCTAssertEqual(entries.count, 201)
        let entry = try await makeClient().historyEntry(mediaID: "m200")
        XCTAssertEqual(entry?.positionSeconds, 42)
    }

    func testHistoryRejectsNonAdvancingPage() async throws {
        MockURLProtocol.handler = { request in
            self.response(for: request, json: #"{"items":[],"total":10,"offset":0,"limit":200,"has_more":true}"#)
        }
        do {
            _ = try await makeClient().watchHistory()
            XCTFail("An empty non-final page cannot advance")
        } catch APIError.invalidResponse {}
    }
}

extension APIClientTests {
    func testCheckedOriginalRequiresCompatibleContainerAndEveryTrack() {
        let video = MediaStreamInfo(index: 0, codecType: "video", codecName: "h264")
        let audio = MediaStreamInfo(index: 1, codecType: "audio", codecName: "aac")
        let dts = MediaStreamInfo(index: 2, codecType: "audio", codecName: "dts")
        let cover = MediaStreamInfo(index: 3, codecType: "video", codecName: "mjpeg", attachedPic: true)
        let unknown = MediaStreamInfo(index: 4, codecType: "audio")
        let native = MediaDetails(formatName: "mov,mp4,m4a", streams: [video, audio, cover])
        let mixed = MediaDetails(formatName: "mp4", streams: [video, audio, dts])
        let incomplete = MediaDetails(formatName: "mp4", streams: [video, unknown])
        let mkv = MediaDetails(formatName: "matroska", streams: [video, audio])
        let pcm = MediaDetails(formatName: "wav", streams: [
            MediaStreamInfo(index: 0, codecType: "audio", codecName: "pcm_s16le")
        ])
        typealias Choice = OriginalDownloadDecision
        XCTAssertEqual(Choice.resolve(details: native, kind: .video, canConvert: true), .direct)
        XCTAssertEqual(Choice.resolve(details: pcm, kind: .audio, canConvert: false), .direct)
        for details in [mixed, mkv] {
            XCTAssertEqual(Choice.resolve(details: details, kind: .video, canConvert: true), .convert)
            XCTAssertEqual(Choice.resolve(details: details, kind: .video, canConvert: false), .unavailable)
        }
        for details in [incomplete, nil] {
            XCTAssertEqual(Choice.resolve(details: details, kind: .video, canConvert: true), .convert)
            XCTAssertEqual(Choice.resolve(details: details, kind: .video, canConvert: false), .confirmUnverified)
        }
    }
}

import Foundation
import XCTest
@testable import OpenVideoNetwork
import OpenVideoCore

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
        token: String? = "secret-token",
        onUnauthorized: (@Sendable () -> Void)? = nil
    ) -> OpenVideoAPIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        return OpenVideoAPIClient(
            configuration: APIConfiguration(
                baseURL: URL(string: "http://127.0.0.1:8080")!,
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

    func testBrowseBuildsPathAndDecodesListing() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/v1/browse")
            XCTAssertEqual(
                URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems,
                [URLQueryItem(name: "path", value: "/Movies")]
            )
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token")
            return self.response(for: request, json: """
            {
              "path": "/Movies",
              "parent_path": "/",
              "items": [
                {
                  "id": "v1",
                  "name": "Trip.mp4",
                  "path": "/Movies/Trip.mp4",
                  "kind": "video",
                  "size_bytes": 1048576,
                  "duration_seconds": 42.5,
                  "width": 1080,
                  "height": 1920,
                  "rotation_degrees": 90,
                  "mime_type": "video/mp4",
                  "subtitle_count": 2
                },
                {
                  "id": "f1",
                  "name": "Home Videos",
                  "path": "/Movies/Home Videos",
                  "kind": "folder"
                }
              ]
            }
            """)
        }

        let listing = try await makeClient().browse(path: "/Movies")
        XCTAssertEqual(listing.path, "/Movies")
        XCTAssertEqual(listing.parentPath, "/")
        XCTAssertEqual(listing.items.count, 2)
        XCTAssertEqual(listing.items[0].orientation, .landscape)
        XCTAssertEqual(listing.items[0].rotationDegrees, 90)
        XCTAssertEqual(listing.items[1].kind, .folder)
    }

    func testPairSendsPINAndDecodesToken() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/api/v1/auth/pair")
            let body = try XCTUnwrap(self.bodyData(from: request))
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: String])
            XCTAssertEqual(object["pin"], "482913")
            XCTAssertEqual(object["device_name"], "Test iPhone")
            return self.response(for: request, json: #"{"client_token":"abc123","device_id":"d1","device_name":"Test iPhone","server_name":"Living Room","server_id":"srv-1"}"#)
        }

        let response = try await makeClient(token: nil).pair(pin: "482913", deviceName: "Test iPhone")
        XCTAssertEqual(response.clientToken, "abc123")
        XCTAssertEqual(response.deviceID, "d1")
        XCTAssertEqual(response.serverName, "Living Room")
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

    func testServerInfoDecodesPairingAndCapabilities() async throws {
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
              "capabilities": ["source_browsing", "hls_transcoding", "device_pairing"]
            }
            """)
        }

        let info = try await makeClient().serverInfo()
        XCTAssertEqual(info.id, "server-info-1")
        XCTAssertEqual(info.name, "Living Room")
        XCTAssertEqual(info.version, "2.4.0")
        XCTAssertEqual(info.pairingRequired, true)
        XCTAssertEqual(info.pairingAvailable, false)
        XCTAssertEqual(info.capabilities, ["source_browsing", "hls_transcoding", "device_pairing"])
        XCTAssertTrue(info.supports(.sourceBrowsing))
        XCTAssertTrue(info.supports(.hlsTranscoding))
        XCTAssertFalse(info.supports(.qualitySelection))
        XCTAssertFalse(info.supports(.imageBrowsing))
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
                {"url": "http://192.168.1.20:8080", "kind": "lan"},
                {"url": "https://media.example.com", "kind": "external"}
              ]
            }
            """)
        }

        let response = try await makeClient(token: "secret-token").serverEndpoints()
        XCTAssertEqual(response.serverID, "server-123")
        XCTAssertEqual(response.endpoints.count, 3)

        let endpoints = response.endpoints.map { $0.model() }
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
              "capability_version": 3,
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
        XCTAssertEqual(info.capabilityVersion, 3)
        XCTAssertEqual(info.audioCapabilities?.containers.contains("caf"), true)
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

    func testSourcesAndOpaqueDirectoryBrowsing() async throws {
        var requested: [String] = []
        MockURLProtocol.handler = { request in
            requested.append("\(request.httpMethod ?? "") \(request.url?.path ?? "")")
            if request.url?.path == "/api/v1/sources" {
                return self.response(for: request, json: #"[{"id":"movies","name":"Movies"}]"#)
            }
            if request.url?.path == "/api/v1/sources/movies/browse" {
                return self.response(for: request, json: """
                {
                  "source_id": "movies",
                  "directory_id": "root-dir",
                  "entries": [
                    {"id": "dir-1", "name": "Sci-Fi", "kind": "directory", "size_bytes": null, "modified_at": 1700000000},
                    {"id": "media-1", "name": "Arrival.mkv", "kind": "video", "size_bytes": 900, "modified_at": 1700000100}
                  ]
                }
                """)
            }
            XCTAssertEqual(
                URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems,
                [URLQueryItem(name: "limit", value: "50"), URLQueryItem(name: "cursor", value: "next")]
            )
            return self.response(for: request, json: #"{"source_id":"movies","directory_id":"dir-1","entries":[]}"#)
        }

        let client = makeClient()
        let sources = try await client.sources()
        XCTAssertEqual(sources, [MediaSource(id: "movies", name: "Movies")])

        let root = try await client.browseSource(sourceID: "movies")
        XCTAssertEqual(root.directoryID, "root-dir")
        XCTAssertEqual(root.items.count, 2)
        XCTAssertEqual(root.items[0].kind, .folder)
        XCTAssertEqual(root.items[1].kind, .video)
        XCTAssertEqual(root.items[1].sizeBytes, 900)

        let child = try await client.browseDirectory(directoryID: "dir-1", limit: 50, cursor: "next")
        XCTAssertEqual(child.directoryID, "dir-1")
        XCTAssertTrue(child.items.isEmpty)
        XCTAssertEqual(requested, [
            "GET /api/v1/sources",
            "GET /api/v1/sources/movies/browse",
            "GET /api/v1/browse/dir-1",
        ])
    }

    func testUnauthorizedErrorSurfacesServerMessage() async {
        MockURLProtocol.handler = { request in
            self.response(for: request, status: 401, json: #"{"error":"Invalid PIN"}"#)
        }

        do {
            _ = try await makeClient(token: nil).pair(pin: "000000", deviceName: "Test")
            XCTFail("Expected pairing to fail")
        } catch let error as APIError {
            XCTAssertEqual(error, .http(status: 401, message: "Invalid PIN"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testUnauthorizedDetailSurfacesAndInvokesHook() async {
        let flag = ClientFlag()
        MockURLProtocol.handler = { request in
            self.response(for: request, status: 401, json: #"{"detail":"Pairing token expired"}"#)
        }

        do {
            _ = try await makeClient(onUnauthorized: { flag.set() }).sources()
            XCTFail("Expected request to fail")
        } catch let error as APIError {
            XCTAssertEqual(error, .http(status: 401, message: "Pairing token expired"))
            XCTAssertTrue(error.isUnauthorized)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertTrue(flag.value)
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

    func testPlaybackSessionDecodesSubtitlesAndResume() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/api/v1/playback/session")
            let body = try XCTUnwrap(self.bodyData(from: request))
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            XCTAssertEqual(object["media_id"] as? String, "v1")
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
            return self.response(for: request, json: """
            {
              "media_id": "v1",
              "mode": "hls",
              "url": "http://127.0.0.1:8080/stream/v1/master.m3u8",
              "subtitles": [
                {"id": "en", "label": "English", "language": "en", "url": "http://127.0.0.1:8080/sub/v1.en.vtt"}
              ],
              "resume_position_seconds": 120.0,
              "duration_seconds": 1800.0
            }
            """)
        }

        let session = try await makeClient().createPlaybackSession(mediaID: "v1")
        XCTAssertEqual(session.mode, .hls)
        XCTAssertEqual(session.subtitles.count, 1)
        XCTAssertEqual(session.subtitles[0].language, "en")
        XCTAssertEqual(session.resumePositionSeconds, 120)
    }

    func testPlaybackSessionDecodesEmbeddedAndSidecarTracks() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/v1/playback/session")
            return self.response(for: request, json: #"""
            {
              "media_id": "media-1",
              "mode": "direct",
              "stream_url": "/api/v1/media/media-1/stream",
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
            """#)
        }

        let session = try await makeClient().createPlaybackSession(mediaID: "media-1")
        XCTAssertEqual(session.subtitles.map(\.id), ["4", "sidecar:0"])
        XCTAssertEqual(session.subtitles.map(\.kind), [.embedded, .sidecar])
        XCTAssertEqual(session.subtitles.map(\.codec), ["subrip", "srt"])
        XCTAssertNil(session.subtitles[1].url.scheme)
        XCTAssertEqual(
            session.subtitles[1].url.relativeString,
            "/api/v1/subtitles/media-1/sidecar/0.vtt"
        )
    }

    func testDirectPlaybackSessionDecodesStreamURL() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/api/v1/playback/session")
            return self.response(
                for: request,
                json: #"{"mode":"direct","stream_url":"/api/v1/media/v1/stream"}"#
            )
        }

        let session = try await makeClient().createPlaybackSession(mediaID: "v1")
        XCTAssertEqual(session.mediaID, "v1")
        XCTAssertEqual(session.mode, .direct)
        XCTAssertEqual(session.url.absoluteString, "http://127.0.0.1:8080/api/v1/media/v1/stream")
        XCTAssertTrue(session.subtitles.isEmpty)
    }

    func testHLSPlaybackSessionDecodesPlaylistURL() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/v1/playback/session")
            return self.response(
                for: request,
                json: #"{"mode":"hls","session_id":"s1","playlist_url":"/api/v1/playback/s1/master.m3u8","video_encoder":"libx264"}"#
            )
        }

        let session = try await makeClient().createPlaybackSession(mediaID: "v1")
        XCTAssertEqual(session.mode, .hls)
        XCTAssertEqual(session.sessionID, "s1")
        XCTAssertEqual(session.videoEncoder, "libx264")
        XCTAssertEqual(session.url.absoluteString, "http://127.0.0.1:8080/api/v1/playback/s1/master.m3u8")
    }

    func testAudioOnlyHLSFallbackSessionDecodes() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/v1/playback/session")
            return self.response(
                for: request,
                json: #"{"mode":"hls","audio_only":true,"session_id":"a1","playlist_url":"/api/v1/playback/a1/master.m3u8"}"#
            )
        }

        let session = try await makeClient().createPlaybackSession(mediaID: "audio-1")
        XCTAssertEqual(session.mode, .hls)
        XCTAssertEqual(session.sessionID, "a1")
        XCTAssertEqual(
            session.url.absoluteString,
            "http://127.0.0.1:8080/api/v1/playback/a1/master.m3u8"
        )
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
                  "aspect_ratio": 1.7777778,
                  "rotation_degrees": 0
                },
                {
                  "index": 1,
                  "codec_type": "audio",
                  "codec_name": "aac",
                  "channels": 2,
                  "channel_layout": "stereo"
                }
              ]
            }
            """)
        }

        let details = try await makeClient().mediaDetails(mediaID: "v1")
        XCTAssertEqual(details.durationSeconds, 42.5)
        XCTAssertEqual(details.videoStream?.codecName, "h264")
        XCTAssertEqual(details.audioStreams.count, 1)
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

    func testHistoryListingDecodesLiveResponseShape() async throws {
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
                  "position_seconds": 42.0,
                  "duration_seconds": 1800.0,
                  "updated_at": "2026-11-20T10:00:00Z"
                }
              ]
            }
            """)
        }

        let entries = try await makeClient().history()
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].mediaID, "m1")
        XCTAssertEqual(entries[0].name, "Movie")
        XCTAssertEqual(entries[0].kind, .video)
        XCTAssertEqual(entries[0].positionSeconds, 42)
        XCTAssertEqual(entries[0].durationSeconds, 1800)
    }

    func testThumbnailRequestUsesJPGExtension() throws {
        let request = try makeClient().thumbnailRequest(mediaID: "abc123")

        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.path, "/api/v1/thumbnails/abc123.jpg")
        XCTAssertNil(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.query)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token")
    }

    func testHistoryUpdateUsesPutAndSnakeCaseBody() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "PUT")
            XCTAssertEqual(request.url?.path, "/api/v1/history/v1")
            let body = try XCTUnwrap(self.bodyData(from: request))
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Double])
            XCTAssertEqual(object["position_seconds"], 45)
            XCTAssertEqual(object["duration_seconds"], 600)
            let response = HTTPURLResponse(url: request.url!, statusCode: 204, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }

        try await makeClient().updateHistory(mediaID: "v1", position: 45, duration: 600)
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
}

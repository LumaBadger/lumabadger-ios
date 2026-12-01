import Foundation
import OpenVideoCore

/// The server's playback response. Direct sessions expose `stream_url`, HLS
/// sessions expose `playlist_url`, and older responses use `url`.
private struct PlaybackSessionResponse: Decodable {
    var mode: PlaybackMode
    var url: URL?
    var streamUrl: URL?
    var playlistUrl: URL?
    var sessionId: String?
    var videoEncoder: String?
    var subtitles: [SubtitleTrack]?
    var subtitleTracks: [SubtitleTrack]?
    var resumePositionSeconds: Double?
    var durationSeconds: Double?
}

private struct PlaybackSessionRequest: Encodable {
    var mediaId: String
    var clientCapabilities: ClientPlaybackCapabilities
}

private struct ClientPlaybackCapabilities: Encodable {
    var videoCodecs: [String]
    var audioCodecs: [String]
    var containers: [String]

    static let appleNative = ClientPlaybackCapabilities(
        videoCodecs: ["h264", "hevc"],
        audioCodecs: ["aac", "alac", "mp3", "pcm"],
        containers: ["mp4", "m4v", "mov", "m4a", "mp3", "wav", "caf", "aiff", "aif", "aac", "adts"]
    )
}

/// REST client for the OpenVideo server. Supports both LAN (HTTP) and remote
/// (HTTPS) base URLs, including Tailscale MagicDNS names and DDNS hosts.
public struct OpenVideoAPIClient: Sendable {
    public let configuration: APIConfiguration
    private let session: URLSession
    private let onUnauthorized: (@Sendable () -> Void)?

    public init(
        configuration: APIConfiguration,
        session: URLSession = .shared,
        onUnauthorized: (@Sendable () -> Void)? = nil
    ) {
        self.configuration = configuration
        self.session = session
        self.onUnauthorized = onUnauthorized
    }

    public var baseURL: URL { configuration.baseURL }

    // MARK: - Endpoints

    public func serverInfo() async throws -> ServerInfo {
        try await send(try request("GET", path: "api/v1/server/info"), as: ServerInfo.self)
    }

    /// Fetches the endpoints advertised by the server. Older servers that do
    /// not implement this endpoint return 404; callers can ignore that error.
    public func serverEndpoints() async throws -> ServerEndpointsResponse {
        try await send(
            try request("GET", path: "api/v1/server/endpoints"),
            as: ServerEndpointsResponse.self
        )
    }

    public func pair(pin: String, deviceName: String) async throws -> PairResponse {
        let body = try makeEncoder().encode(PairRequest(pin: pin, deviceName: deviceName))
        var request = try request("POST", path: "api/v1/auth/pair", body: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return try await send(request, as: PairResponse.self)
    }

    public func pairedDevices() async throws -> [PairedDevice] {
        try await send(
            try request("GET", path: "api/v1/auth/devices"),
            as: [PairedDevice].self
        )
    }

    public func revokeDevice(id: String) async throws {
        let request = try request(
            "DELETE",
            path: "api/v1/auth/devices/\(pathEscape(id))"
        )
        _ = try await sendWithoutContent(request)
    }

    public func browse(path: String) async throws -> DirectoryListing {
        let request = try request(
            "GET",
            path: "api/v1/browse",
            query: [URLQueryItem(name: "path", value: path)]
        )
        return try await send(request, as: DirectoryListing.self)
    }

    public func sources() async throws -> [MediaSource] {
        try await send(try request("GET", path: "api/v1/sources"), as: [MediaSource].self)
    }

    public func browseSource(
        sourceID: String,
        limit: Int? = nil,
        cursor: String? = nil
    ) async throws -> SourceDirectoryListing {
        try await browseIdentifiers(
            path: "api/v1/sources/\(pathEscape(sourceID))/browse",
            limit: limit,
            cursor: cursor
        )
    }

    public func browseDirectory(
        directoryID: String,
        limit: Int? = nil,
        cursor: String? = nil
    ) async throws -> SourceDirectoryListing {
        try await browseIdentifiers(
            path: "api/v1/browse/\(pathEscape(directoryID))",
            limit: limit,
            cursor: cursor
        )
    }

    private func browseIdentifiers(
        path: String,
        limit: Int?,
        cursor: String?
    ) async throws -> SourceDirectoryListing {
        var query: [URLQueryItem] = []
        if let limit {
            query.append(URLQueryItem(name: "limit", value: String(limit)))
        }
        if let cursor, !cursor.isEmpty {
            query.append(URLQueryItem(name: "cursor", value: cursor))
        }
        return try await send(
            try request("GET", path: path, query: query),
            as: SourceDirectoryListing.self
        )
    }

    public func createPlaybackSession(mediaID: String, quality: String? = nil) async throws -> PlaybackSession {
        var query: [URLQueryItem] = []
        if let quality {
            query.append(URLQueryItem(name: "quality", value: quality))
        }
        let body = try makeEncoder().encode(
            PlaybackSessionRequest(
                mediaId: mediaID,
                clientCapabilities: .appleNative
            )
        )
        var request = try request("POST", path: "api/v1/playback/session", query: query, body: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let response = try await send(request, as: PlaybackSessionResponse.self)
        guard let url = response.streamUrl ?? response.playlistUrl ?? response.url else {
            throw APIError.decodingFailed("Playback response did not include a stream URL.")
        }
        return PlaybackSession(
            mediaID: mediaID,
            mode: response.mode,
            url: absoluteURL(from: url),
            sessionID: response.sessionId,
            videoEncoder: response.videoEncoder,
            subtitles: response.subtitleTracks ?? response.subtitles ?? [],
            resumePositionSeconds: response.resumePositionSeconds,
            durationSeconds: response.durationSeconds
        )
    }

    public func endPlaybackSession(sessionID: String) async throws {
        let request = try request(
            "DELETE",
            path: "api/v1/playback/\(pathEscape(sessionID))"
        )
        _ = try await sendWithoutContent(request)
    }

    public func updateHistory(mediaID: String, position: Double, duration: Double) async throws {
        let body = try makeEncoder().encode(
            HistoryUpdate(positionSeconds: position, durationSeconds: duration)
        )
        let path = "api/v1/history/\(pathEscape(mediaID))"
        var request = try request("PUT", path: path, body: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        _ = try await sendWithoutContent(request)
    }

    public func history() async throws -> [HistoryEntry] {
        let response = try await send(
            try request("GET", path: "api/v1/history"),
            as: HistoryResponse.self
        )
        return response.items
    }

    public func deleteHistoryEntry(mediaID: String) async throws {
        _ = try await sendWithoutContent(
            try request("DELETE", path: "api/v1/history/\(pathEscape(mediaID))")
        )
    }

    public func clearHistory() async throws {
        _ = try await sendWithoutContent(
            try request("DELETE", path: "api/v1/history")
        )
    }

    public func mediaDetails(mediaID: String) async throws -> MediaDetails {
        try await send(
            try request("GET", path: "api/v1/media/\(pathEscape(mediaID))"),
            as: MediaDetails.self
        )
    }

    public func subtitleURL(mediaID: String, trackID: String) -> URL? {
        try? url(
            path: "api/v1/subtitles/\(pathEscape(mediaID))/\(pathEscape(trackID)).vtt",
            query: []
        )
    }

    public func imageData(mediaID: String) async throws -> Data {
        try await perform(try downloadRequest(mediaID: mediaID)).0
    }

    public func thumbnailRequest(mediaID: String) throws -> URLRequest {
        try request(
            "GET",
            path: "api/v1/thumbnails/\(pathEscape(mediaID)).jpg"
        )
    }

    public func downloadRequest(mediaID: String) throws -> URLRequest {
        try request("GET", path: "api/v1/media/\(pathEscape(mediaID))/download")
    }

    // MARK: - Conversion and download jobs

    /// Asks the server to convert an asset for offline playback. A server may
    /// reuse an existing ready job, so callers should follow the returned job's
    /// status rather than assuming a new conversion was started.
    public func createDownloadJob(
        mediaID: String,
        quality: DownloadQuality? = nil
    ) async throws -> DownloadJob {
        let body = try makeEncoder().encode(
            CreateDownloadJobRequest(mediaID: mediaID, quality: quality?.serverValue)
        )
        var request = try request("POST", path: "api/v1/downloads", body: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, _) = try await performRaw(request)
        return try decodeDownloadJob(data)
    }

    public func downloadJob(id: String) async throws -> DownloadJob {
        let (data, _) = try await performRaw(
            try request("GET", path: "api/v1/downloads/\(pathEscape(id))")
        )
        return try decodeDownloadJob(data)
    }

    public func downloadJobs() async throws -> [DownloadJob] {
        let (data, _) = try await performRaw(
            try request("GET", path: "api/v1/downloads")
        )
        let decoder = JSONDecoder()
        if let jobs = try? decoder.decode([DownloadJobDTO].self, from: data) {
            return jobs.map { $0.model() }
        }
        do {
            return try decoder.decode(DownloadJobListEnvelope.self, from: data).jobs.map { $0.model() }
        } catch {
            throw APIError.decodingFailed(String(describing: error))
        }
    }

    /// A request for the converted artifact. Callers may add a `Range` header
    /// to resume a partial transfer.
    public func downloadJobFileRequest(id: String) throws -> URLRequest {
        try request("GET", path: "api/v1/downloads/\(pathEscape(id))/file")
    }

    public func acknowledgeDownloadJob(id: String) async throws {
        _ = try await performRaw(
            try request("POST", path: "api/v1/downloads/\(pathEscape(id))/acknowledge")
        )
    }

    public func cancelDownloadJob(id: String) async throws {
        _ = try await performRaw(
            try request("DELETE", path: "api/v1/downloads/\(pathEscape(id))")
        )
    }

    private func decodeDownloadJob(_ data: Data) throws -> DownloadJob {
        do {
            return try JSONDecoder().decode(DownloadJobDTO.self, from: data).model()
        } catch {
            throw APIError.decodingFailed(String(describing: error))
        }
    }

    private func performRaw(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw APIError.transport(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 {
                onUnauthorized?()
            }
            let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data)
            throw DownloadJobError(
                status: http.statusCode,
                code: envelope?.machineCode,
                message: envelope?.userMessage,
                retryAfter: retryAfter(from: http)
            )
        }
        return (data, http)
    }

    private func retryAfter(from response: HTTPURLResponse) -> TimeInterval? {
        guard let raw = response.value(forHTTPHeaderField: "Retry-After") else { return nil }
        let value = raw.trimmingCharacters(in: .whitespaces)
        if let seconds = TimeInterval(value) {
            return max(seconds, 0)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: value).map { max($0.timeIntervalSinceNow, 0) }
    }

    // MARK: - Request plumbing

    private func pathEscape(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }

    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return encoder
    }

    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private func absoluteURL(from url: URL) -> URL {
        guard url.scheme == nil else { return url }
        return URL(string: url.relativeString, relativeTo: configuration.baseURL)?.absoluteURL ?? url
    }

    private func url(path: String, query: [URLQueryItem]) throws -> URL {
        guard var components = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false) else {
            throw APIError.invalidBaseURL
        }
        var basePath = components.path
        if basePath.hasSuffix("/") {
            basePath.removeLast()
        }
        let suffix = path.hasPrefix("/") ? String(path.dropFirst()) : path
        components.path = basePath + "/" + suffix
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else { throw APIError.invalidBaseURL }
        return url
    }

    private func request(
        _ method: String,
        path: String,
        query: [URLQueryItem] = [],
        body: Data? = nil
    ) throws -> URLRequest {
        var request = URLRequest(url: try url(path: path, query: query))
        request.httpMethod = method
        request.httpBody = body
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = configuration.token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func send<T: Decodable>(_ request: URLRequest, as type: T.Type) async throws -> T {
        let (data, _) = try await perform(request)
        do {
            return try makeDecoder().decode(T.self, from: data)
        } catch {
            throw APIError.decodingFailed(String(describing: error))
        }
    }

    @discardableResult
    private func sendWithoutContent(_ request: URLRequest) async throws -> Data {
        try await perform(request).0
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw APIError.transport(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 {
                onUnauthorized?()
            }
            let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data)
            throw APIError.http(status: http.statusCode, message: envelope?.displayMessage)
        }
        return (data, http)
    }
}

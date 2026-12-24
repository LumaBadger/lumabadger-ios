import Foundation
import LumaBadgerCore

/// The discriminated playback response. Direct sessions expose `stream_url`,
/// HLS sessions expose `playlist_url`; `mode` selects the active member.
private struct PlaybackResponseEnvelope: Decodable {
    var mode: PlaybackMode
    var streamURL: URL?
    var playlistURL: URL?
    var sessionID: String?
    var videoEncoder: String?
    var remux: Bool?
    var audioOnly: Bool?
    var startSeconds: Double?
    var durationSeconds: Double?
    var resumePositionSeconds: Double?
    var subtitleTracks: [SubtitleTrack]?

    enum CodingKeys: String, CodingKey {
        case mode
        case streamURL = "streamUrl"
        case playlistURL = "playlistUrl"
        case sessionID = "sessionId"
        case videoEncoder
        case remux
        case audioOnly
        case startSeconds
        case durationSeconds
        case resumePositionSeconds
        case subtitleTracks
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let mode = try container.decode(PlaybackMode.self, forKey: .mode)
        self.mode = mode
        self.durationSeconds = try container.decode(Double?.self, forKey: .durationSeconds)
        self.resumePositionSeconds = try container.decode(Double.self, forKey: .resumePositionSeconds)
        self.subtitleTracks = try container.decode([SubtitleTrack].self, forKey: .subtitleTracks)

        switch mode {
        case .direct:
            self.streamURL = try container.decode(URL.self, forKey: .streamURL)
            self.playlistURL = nil
            self.sessionID = nil
            self.videoEncoder = nil
            self.remux = nil
            self.audioOnly = nil
            self.startSeconds = nil
        case .hls:
            self.sessionID = try container.decode(String.self, forKey: .sessionID)
            self.playlistURL = try container.decode(URL.self, forKey: .playlistURL)
            self.videoEncoder = try container.decode(String.self, forKey: .videoEncoder)
            self.remux = try container.decode(Bool.self, forKey: .remux)
            self.audioOnly = try container.decode(Bool.self, forKey: .audioOnly)
            self.startSeconds = try container.decode(Double.self, forKey: .startSeconds)
            self.streamURL = nil
        }
    }
}

private struct PlaybackSessionRequest: Encodable {
    var mediaId: String
    var clientCapabilities: ClientPlaybackCapabilities?
    var quality: String?
    var startSeconds: Double
}

public struct ClientPlaybackCapabilities: Encodable, Sendable {
    public var videoCodecs: [String]
    public var audioCodecs: [String]
    public var containers: [String]

    public init(videoCodecs: [String], audioCodecs: [String], containers: [String]) {
        self.videoCodecs = videoCodecs
        self.audioCodecs = audioCodecs
        self.containers = containers
    }

    public static let appleNative = ClientPlaybackCapabilities(
        videoCodecs: ["h264", "hevc"],
        audioCodecs: ["aac", "alac", "mp3", "pcm"],
        containers: ["mp4", "m4v", "mov", "m4a", "mp3", "wav", "caf", "aiff", "aif", "aac", "adts"]
    )
}

/// REST client for the LumaBadger server. Supports both LAN (HTTP) and remote
/// (HTTPS) base URLs, including Tailscale MagicDNS names and DDNS hosts.
public struct LumaBadgerAPIClient: Sendable {
    public let configuration: APIConfiguration
    private let session: URLSession
    private let requestTimeout: TimeInterval
    private let onUnauthorized: (@Sendable () -> Void)?

    public init(
        configuration: APIConfiguration,
        session: URLSession = .shared,
        requestTimeout: TimeInterval = 30,
        onUnauthorized: (@Sendable () -> Void)? = nil
    ) {
        self.configuration = configuration
        self.session = session
        self.requestTimeout = requestTimeout
        self.onUnauthorized = onUnauthorized
    }

    public var baseURL: URL { configuration.baseURL }

    // MARK: - Endpoints

    /// Reads the server info.
    ///
    /// A server that reports no `capability_version`, or one below the client's
    /// floor, cannot be used by this client. The client refuses to talk to it
    /// instead of failing later on an unsupported operation.
    public func serverInfo() async throws -> ServerInfo {
        let (data, _) = try await perform(try request("GET", path: "api/v1/server/info"))
        let decoder = makeDecoder()
        guard let probe = try? decoder.decode(ServerInfoCompatibilityProbe.self, from: data),
              probe.identifiesServer
        else {
            throw APIError.decodingFailed("The server info response could not be read.")
        }
        guard ServerCapabilityCompatibility.isSupported(capabilityVersion: probe.capabilityVersion) else {
            throw APIError.unsupportedServer(capabilityVersion: probe.capabilityVersion)
        }
        do {
            return try decoder.decode(ServerInfo.self, from: data)
        } catch {
            throw APIError.decodingFailed(String(describing: error))
        }
    }

    /// Fetches the endpoints advertised by the server.
    public func serverEndpoints() async throws -> ServerEndpointsResponse {
        try await send(
            try request("GET", path: "api/v1/server/endpoints"),
            as: ServerEndpointsResponse.self
        )
    }

    /// Issues a short-lived pairing PIN. Only succeeds for loopback requests.
    public func issuePairingPin() async throws -> PinResponse {
        try await send(
            try request("POST", path: "api/v1/auth/pin"),
            as: PinResponse.self
        )
    }

    public func pair(pin: String, deviceName: String) async throws -> PairedDeviceResponse {
        let body = try makeEncoder().encode(PairRequest(pin: pin, deviceName: deviceName))
        var request = try request("POST", path: "api/v1/auth/pair", body: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return try await send(request, as: PairedDeviceResponse.self)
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

    public func browse(
        path: String,
        limit: Int? = nil,
        offset: Int? = nil
    ) async throws -> BrowseListing {
        var query = [URLQueryItem(name: "path", value: path)]
        if let limit {
            query.append(URLQueryItem(name: "limit", value: String(limit)))
        }
        if let offset {
            query.append(URLQueryItem(name: "offset", value: String(offset)))
        }
        return try await send(
            try request("GET", path: "api/v1/browse", query: query),
            as: BrowseListing.self
        )
    }

    public func sources() async throws -> [MediaSource] {
        try await send(try request("GET", path: "api/v1/sources"), as: [MediaSource].self)
    }

    public func browseSource(
        sourceID: String,
        limit: Int? = nil,
        offset: Int? = nil
    ) async throws -> BrowseListing {
        try await browseIdentifiers(
            path: "api/v1/sources/\(pathEscape(sourceID))/browse",
            limit: limit,
            offset: offset
        )
    }

    public func browseDirectory(
        directoryID: String,
        limit: Int? = nil,
        offset: Int? = nil
    ) async throws -> BrowseListing {
        try await browseIdentifiers(
            path: "api/v1/browse/\(pathEscape(directoryID))",
            limit: limit,
            offset: offset
        )
    }

    private func browseIdentifiers(
        path: String,
        limit: Int?,
        offset: Int?
    ) async throws -> BrowseListing {
        var query: [URLQueryItem] = []
        if let limit {
            query.append(URLQueryItem(name: "limit", value: String(limit)))
        }
        if let offset {
            query.append(URLQueryItem(name: "offset", value: String(offset)))
        }
        return try await send(
            try request("GET", path: path, query: query),
            as: BrowseListing.self
        )
    }

    public func createPlaybackSession(
        mediaID: String,
        quality: String? = nil,
        startSeconds: Double = 0
    ) async throws -> PlaybackSession {
        let body = try makeEncoder().encode(
            PlaybackSessionRequest(
                mediaId: mediaID,
                clientCapabilities: quality == nil ? .appleNative : nil,
                quality: quality,
                startSeconds: startSeconds
            )
        )
        var request = try request("POST", path: "api/v1/playback/session", body: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let response = try await send(request, as: PlaybackResponseEnvelope.self)

        let url: URL
        switch response.mode {
        case .direct:
            guard let streamURL = response.streamURL else {
                throw APIError.decodingFailed("Direct playback response did not include a stream URL.")
            }
            url = streamURL
        case .hls:
            guard let playlistURL = response.playlistURL else {
                throw APIError.decodingFailed("HLS playback response did not include a playlist URL.")
            }
            url = playlistURL
        }

        let subtitles = (response.subtitleTracks ?? []).map { track in
            var resolved = track
            resolved.url = absoluteURL(from: track.url)
            return resolved
        }

        return PlaybackSession(
            mediaID: mediaID,
            mode: response.mode,
            url: absoluteURL(from: url),
            sessionID: response.sessionID,
            videoEncoder: response.videoEncoder,
            remux: response.remux ?? false,
            audioOnly: response.audioOnly ?? false,
            startSeconds: response.startSeconds ?? 0,
            subtitles: subtitles,
            resumePositionSeconds: response.resumePositionSeconds ?? 0,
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

    /// Reports the server's transcode progress for an HLS playback session.
    /// Polling this endpoint also counts as session activity.
    public func playbackSessionStatus(sessionID: String) async throws -> PlaybackSessionStatus {
        try await send(
            try request("GET", path: "api/v1/playback/\(pathEscape(sessionID))"),
            as: PlaybackSessionStatus.self
        )
    }

    /// Reads `#EXT-X-TARGETDURATION` from an HLS media playlist. Master
    /// playlists are followed through their first advertised variant.
    /// Returns nil when the playlist is unavailable or does not declare one.
    public func hlsTargetDuration(for playlistURL: URL) async -> Double? {
        var url = playlistURL
        for _ in 0..<2 {
            guard let playlist = try? await fetchPlaylist(at: url) else { return nil }
            if let duration = Self.targetDuration(inHLSPlaylist: playlist) {
                return duration
            }
            guard let variant = Self.firstVariantURL(inHLSPlaylist: playlist, relativeTo: url) else {
                return nil
            }
            url = variant
        }
        return nil
    }

    private func fetchPlaylist(at url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue(
            "application/vnd.apple.mpegurl, application/x-mpegURL, */*",
            forHTTPHeaderField: "Accept"
        )
        if let token = configuration.token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, _) = try await perform(request)
        return String(decoding: data, as: UTF8.self)
    }

    private static func targetDuration(inHLSPlaylist playlist: String) -> Double? {
        let prefix = "#EXT-X-TARGETDURATION:"
        for rawLine in playlist.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix(prefix) else { continue }
            let value = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            guard let seconds = Double(value), seconds.isFinite, seconds > 0 else { continue }
            return seconds
        }
        return nil
    }

    private static func firstVariantURL(inHLSPlaylist playlist: String, relativeTo baseURL: URL) -> URL? {
        var expectsVariant = false
        for rawLine in playlist.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("#EXT-X-STREAM-INF:") {
                expectsVariant = true
                continue
            }
            guard expectsVariant, !line.hasPrefix("#") else { continue }
            return URL(string: line, relativeTo: baseURL)?.absoluteURL
        }
        return nil
    }

    @discardableResult
    public func updateHistory(
        mediaID: String,
        position: Double,
        duration: Double
    ) async throws -> PlaybackProgressResponse {
        let body = try makeEncoder().encode(
            HistoryUpdate(positionSeconds: position, durationSeconds: duration)
        )
        let path = "api/v1/history/\(pathEscape(mediaID))"
        var request = try request("PUT", path: path, body: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return try await send(request, as: PlaybackProgressResponse.self)
    }

    public func history(limit: Int? = nil, offset: Int? = nil) async throws -> [HistoryEntry] {
        try await historyPage(limit: limit, offset: offset).items
    }

    /// Use the server's actual page size and stop early for a single resume lookup.
    public func watchHistory(until mediaID: String? = nil) async throws -> [HistoryEntry] {
        var entries: [HistoryEntry] = []
        var offset = 0
        repeat {
            try Task.checkCancellation()
            let page = try await historyPage(limit: nil, offset: offset)
            guard page.offset == offset else { throw APIError.invalidResponse }
            entries += page.items
            if let mediaID, page.items.contains(where: { $0.mediaID == mediaID }) { break }
            guard page.hasMore else { break }
            guard !page.items.isEmpty else { throw APIError.invalidResponse }
            offset += page.items.count
        } while true
        return entries
    }

    public func historyEntry(mediaID: String) async throws -> HistoryEntry? {
        try await watchHistory(until: mediaID).first { $0.mediaID == mediaID }
    }

    private func historyPage(limit: Int?, offset: Int?) async throws -> HistoryListing {
        var query: [URLQueryItem] = []
        if let limit {
            query.append(URLQueryItem(name: "limit", value: String(limit)))
        }
        if let offset {
            query.append(URLQueryItem(name: "offset", value: String(offset)))
        }
        let response = try await send(
            try request("GET", path: "api/v1/history", query: query),
            as: HistoryListing.self
        )
        return response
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
        quality: DownloadQuality? = nil,
        clientCapabilities: ClientPlaybackCapabilities? = .appleNative
    ) async throws -> DownloadJob {
        let body = try makeEncoder().encode(
            CreateDownloadJobRequest(
                mediaID: mediaID,
                quality: quality?.serverValue,
                clientCapabilities: clientCapabilities
            )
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

    public func downloadJobs(limit: Int? = nil, offset: Int? = nil) async throws -> [DownloadJob] {
        var query: [URLQueryItem] = []
        if let limit {
            query.append(URLQueryItem(name: "limit", value: String(limit)))
        }
        if let offset {
            query.append(URLQueryItem(name: "offset", value: String(offset)))
        }
        let (data, _) = try await performRaw(
            try request("GET", path: "api/v1/downloads", query: query)
        )
        do {
            return try makeDecoder()
                .decode(DownloadListing.self, from: data)
                .items
                .map { $0.model() }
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
            return try makeDecoder().decode(DownloadJobResponse.self, from: data).model()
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
            let envelope = try? makeDecoder().decode(APIErrorResponse.self, from: data)
            throw DownloadJobError(
                status: http.statusCode,
                code: envelope?.error.code,
                message: envelope?.error.message,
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
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: string) {
                return date
            }
            formatter.formatOptions.insert(.withFractionalSeconds)
            if let date = formatter.date(from: string) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO-8601 date '\(string)'."
            )
        }
        return decoder
    }

    /// Server paths begin at the API root, which can sit below a proxy prefix.
    public func absoluteURL(from url: URL) -> URL {
        guard url.scheme == nil else { return url }
        let relative = String(url.relativeString.drop(while: { $0 == "/" }))
        let root = configuration.baseURL.appendingPathComponent("", isDirectory: true)
        return URL(string: relative, relativeTo: root)?.absoluteURL ?? url
    }

    private func url(path: String, query: [URLQueryItem]) throws -> URL {
        guard var components = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false) else {
            throw APIError.invalidBaseURL
        }
        var basePath = components.percentEncodedPath
        if basePath.hasSuffix("/") {
            basePath.removeLast()
        }
        let suffix = path.hasPrefix("/") ? String(path.dropFirst()) : path
        components.percentEncodedPath = basePath + "/" + suffix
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
        request.timeoutInterval = requestTimeout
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
            let envelope = try? makeDecoder().decode(APIErrorResponse.self, from: data)
            throw APIError.http(
                status: http.statusCode,
                code: envelope?.error.code,
                message: envelope?.error.message,
                details: envelope?.error.details,
                retryAfter: retryAfter(from: http)
            )
        }
        return (data, http)
    }
}

/// Final check for originals whose extension passed the browser's initial filter.
public enum OriginalDownloadDecision: Equatable, Sendable {
    case direct, convert, confirmUnverified, unavailable

    public static func resolve(
        details: MediaDetails?, kind: MediaItem.Kind, canConvert: Bool
    ) -> Self {
        let unknown: Self = canConvert ? .convert : .confirmUnverified
        let unsupported: Self = canConvert ? .convert : .unavailable
        guard let details, let format = details.formatName, !format.isEmpty else { return unknown }
        let capabilities = ClientPlaybackCapabilities.appleNative
        let formats = format.lowercased().split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        guard formats.contains(where: capabilities.containers.contains) else { return unsupported }
        let tracks = details.streams.filter { $0.isAudio || ($0.isVideo && !$0.attachedPic) }
        guard tracks.contains(where: { kind == .video ? $0.isVideo : $0.isAudio }) else { return unknown }
        var incomplete = false
        for track in tracks {
            guard let codec = track.codecName?.lowercased(), !codec.isEmpty else {
                incomplete = true
                continue
            }
            if track.isVideo {
                guard capabilities.videoCodecs.contains(codec) else { return unsupported }
            } else {
                let name = codec.hasPrefix("pcm_") ? "pcm" : codec
                guard capabilities.audioCodecs.contains(name) else { return unsupported }
            }
        }
        return incomplete ? unknown : .direct
    }
}

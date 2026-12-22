# LumaBadger iOS Gap Report — API Contract v11.5.1

Audit date: 2026-12-22
Contract: `contracts/openapi.yaml` v11.5.1
Changelog reviewed: `contracts/CHANGELOG.md`
Scope: all 34 operations, 30 component schemas, shared parameters, enums, request bodies, response bodies, and error responses.

## Result

No PARTIAL, DIVERGENT, MISSING, or open SPEC_ISSUE client items remain. Contract v11.5.0 changes no schema, status code, header, error code, or `capability_version` (it stays at 6); it changes error semantics: the shared `Forbidden` (`403`) response now also covers an operating-system privacy denial — a launchd-started server cannot raise a consent prompt for `~/Desktop`, `~/Documents`, `~/Downloads`, or the Photos library, so the response names the server binary that must be granted Full Disk Access — and `PlaybackSessionStatus.error` now carries the encoder failure summary followed by a bounded tail of the ffmpeg stderr output (paths redacted), with the HLS playlist route returning the same detail under its `502`. The client keeps `401` and `403` distinct, surfaces the server's privacy-denial message verbatim, falls back to Full Disk Access wording when the server sends no message, classifies a download `403` as a non-retryable `ACCESS_DENIED` failure, and surfaces the encoder failure summary plus stderr tail from the playback status and the `502` playlist response, trimmed and capped at 4,000 characters (`Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/APIError.swift:1`, `Packages/LumaBadgerKit/Sources/LumaBadgerStorage/DownloadSupport.swift:1`, `Packages/LumaBadgerKit/Sources/LumaBadgerPlayer/PlaybackController.swift:1`). Contract v11.4.0 changes no schema, status code, header, error code, or `capability_version` (it stays at 6); it changes capability semantics: `GET /api/v1/server/info` now recomputes conversion readiness on every request and advertises `download_jobs` and `download_quality_renditions` only while ffmpeg and ffprobe are available and the download cache has free disk space above the configured disk buffer, while the direct Original-file download capability stays advertised. The client gates offline-conversion controls on the advertised capability list and now refreshes the cached capabilities when the server reports lost readiness with `FFMPEG_UNAVAILABLE` or `DISK_LOW` during job creation, job polling, or a failed, canceled, or expired job, so a capability that disappears between requests is reflected in the UI (`Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/ConversionReadiness.swift:1`, `Packages/LumaBadgerKit/Sources/LumaBadgerStorage/DownloadManager.swift:24`, `Packages/LumaBadgerKit/Sources/LumaBadgerUI/AppEnvironment.swift:612`). The expected `415`, `422`, `429`, and `503` create/poll responses are treated as normal outcomes. Job creation is covered for both contract responses: the `202` new-job response and the `200` reused-active-job response decode into the same `DownloadJob` shape (`Packages/LumaBadgerKit/Tests/LumaBadgerNetworkTests/DownloadJobTests.swift:93`, `Packages/LumaBadgerKit/Tests/LumaBadgerNetworkTests/DownloadJobTests.swift:132`). Client-side compatibility handling for an unsupported server is implemented outside the wire contract: a server whose `capability_version` is missing or below the client floor (`capability_version` 3) makes `GET /api/v1/server/info` fail with `APIError.unsupportedServer`, and the app shows the server-update screen instead of issuing unsupported API calls (`Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/ServerInfoCompatibilityProbe.swift:1`, `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:113`, `Packages/LumaBadgerKit/Sources/LumaBadgerUI/Views/ServerUpdateRequiredView.swift:1`). Contract v11.3.1 is a documentation-only patch that points every download reference at the canonical download operations in `openapi.yaml` — job creation (`202` for a new job, `200` for a reused active one), polling, artifact download, acknowledge, and cancel — and changes no schema, status code, header, error code, capability, or behavior, so the v11.3.0 audit result still holds. Contract v11.3.0 adds `server_id` to `PairedDeviceResponse` and `PinResponse`; the server was confirmed on 2026-12-15 to emit `server_id` on both pairing responses and to keep it stable and consistent across `/api/v1/server/info`, `/api/v1/server/endpoints`, Bonjour TXT, and pairing responses; the client decodes it, verifies it against the identity the paired address reports through unauthenticated `GET /api/v1/server/info`, and stores the resolved identity in the saved bookmark. Contract v11.2.0 replaces the shared `low|medium|high` quality values with explicit `480p|720p|1080p`, makes an explicit download quality a maximum output height without upscaling, keeps `GET /api/v1/media/{id}/download` Original-only, and advertises `download_quality_renditions` under `capability_version: 6`. The Swift client gates explicit streaming quality on v6 and `quality_selection`, gates explicit download renditions on v6, `download_jobs`, and `download_quality_renditions`, routes non-Original video downloads through `POST /api/v1/downloads`, and migrates persisted `high|medium|low` values to internal `p1080|p720|p480` values. Contract v11.0.2 resolved D2 by making `BrowseListing.limit` a required non-null integer; D1 remains a valid OpenAPI modeling note with no server-side fix required.

The client uses `JSONDecoder`/`JSONEncoder` with `.convertFromSnakeCase`/`.convertToSnakeCase`, and every custom `CodingKeys` declaration uses the converted camel-case keys. Datetimes use a custom ISO-8601 decoder that accepts timestamps with or without fractional seconds. Unknown enum values fail only where the contract marks the enum closed.

## Changes since the v11.2.0 report

| Change | Previous | Current |
|---|---|---|
| Contract version (v11.1.0 report) | v11.0.2 | v11.1.0 |
| Contract version (v11.2.0 report) | v11.1.0 | v11.2.0 |
| Contract version (v11.3.0 report) | v11.2.0 | v11.3.0 |
| Contract version (v11.3.1 report) | v11.3.0 | v11.3.1 |
| Contract version (v11.4.0 report) | v11.3.1 | v11.4.0 |
| Contract version (this report) | v11.4.0 | v11.5.0 |
| Forbidden (403) semantics | Loopback-only, remote-access, or path-sandbox violation | Also covers an operating-system privacy denial; the response names the server binary that needs Full Disk Access, and the client surfaces that message verbatim |
| Encoder failure detail | `PlaybackSessionStatus.error` carried only the encoder failure summary | The summary is followed by a bounded tail of the ffmpeg stderr output (paths redacted); the HLS playlist route returns the same detail with its `502` |
| Conversion readiness | `download_jobs` and `download_quality_renditions` advertised unconditionally | Both capabilities are advertised only while conversion is operational and are recomputed on every `GET /api/v1/server/info` request; the client refreshes its cached capabilities when `FFMPEG_UNAVAILABLE` or `DISK_LOW` is reported |
| Pairing identity | No `server_id` in pairing responses | `server_id` in `PairedDeviceResponse` and `PinResponse`; the client verifies it against the paired address's `GET /api/v1/server/info` identity before saving the token |
| Quality enum | `low`/`medium`/`high` | `480p`/`720p`/`1080p`, with no aliases |
| Download rendition behavior | Quality reused the conversion presets | Quality is a maximum output height; compatible sources may copy or remux, larger sources are scaled down, and nothing is upscaled |
| Download capability | `download_jobs` only | v6 adds `download_quality_renditions`; non-Original downloads use `POST /api/v1/downloads` while the direct download route stays Original-only |
| Playback session status | No status endpoint | `GET /api/v1/playback/{session_id}` with `PlaybackSessionStatus` |
| `PlaybackSessionStatus` | Not present | Required `session_id`, closed `state`, `start_seconds`, `produced_seconds`, `target_duration`, `endlist`, `expires_in_seconds`, nullable `error` |
| HLS resume behavior | Seek within the advertised range only | Strategy A seek when already seekable; strategy B detach and poll status until `start_seconds + produced_seconds` reaches the target; paused sessions keep alive with status polling |
| Error retry metadata | `Retry-After` preserved for download errors | `APIError.http` now retains `retryAfter` for all HTTP errors |
| Endpoints | 33 audited | 34 audited |
| Schemas | 29 audited | 30 audited |
| D1 (playback `oneOf` envelope) | Open client-modeling note | Unchanged; valid OpenAPI, no server-side fix required |
| D2 (`BrowseListing.limit`) | Resolved in v11.0.2 | Unchanged |


## Shared parameters

| Spec item | Status | Client file:line | Notes |
|---|---|---|---|
| `MediaId` path parameter | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:108` | Used by media, stream, download, thumbnail, playback, subtitle, and history methods; path-escaped. |
| `DeviceId` path parameter | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:142` | Used by device revocation. |
| `JobId` path parameter | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:368` | Used by job get, delete, file, and acknowledge methods. |
| `SessionId` path parameter | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:266` | Session deletion and HLS URLs are built from the returned session. |
| `SourceId` path parameter | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:172` | Used by source browse. |
| `Limit` query parameter | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:150` | Optional, `1...1000`, omitted when nil; used by browse and list endpoints. |
| `Offset` query parameter | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:150` | Optional, `>= 0`, omitted when nil. |
| `Range` header | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:398` | Callers add `Range` to the download file request; URLSession/AVPlayer issue range requests for media and HLS. |
| `bearerAuth` security scheme | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:430` | Bearer token is attached to JSON and media requests; `PlaybackController.swift:602` attaches it to AVURLAsset requests. |
| `Unauthorized` (401) response | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/APIError.swift:66` | Typed status/envelope; `isUnauthorized` means exactly 401. |
| `Forbidden` (403) response | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/APIError.swift:66` | Distinct from 401 via the retained HTTP status code and `isForbidden`. Since v11.5.0 it also covers a macOS privacy denial; the server's actionable message is surfaced verbatim, with Full Disk Access wording as the fallback. |
| `NotFound` (404) response | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/APIError.swift:66` | Preserved status and envelope. |
| `ValidationError` (422) response | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/APIError.swift:4` | `loc` accepts strings and integers; integers are normalized to strings for display. |
| `RangeNotSatisfiable` (416) response | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/APIError.swift:66` | Preserved status and envelope for transfer restart handling. |
| `ServiceUnavailable` (503) response | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/APIError.swift:66` | Preserved status, envelope, and `Retry-After` where applicable. |

## Endpoint audit

| Spec item | Status | Client file:line | Notes |
|---|---|---|---|
| `GET /api/v1/server/info` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:108` | Unauthenticated probe; no parameters; `ServerInfo` response. 401/403/404/422/503 use the typed envelope. Since v11.4.0 the server recomputes conversion readiness per request and may omit `download_jobs` and `download_quality_renditions`; the client stores the returned capability list verbatim and refreshes it on readiness loss (`Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/ServerDTOs.swift:111`). |
| `GET /api/v1/server/endpoints` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:113` | Authenticated; `ServerEndpoints` response; 404 is treated as no advertised endpoints by connection code. |
| `POST /api/v1/auth/pin` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:121` | No body; `PinResponse` with optional `server_id` since v11.3.0; 401/403/404/422/503 typed. |
| `POST /api/v1/auth/pair` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:128` | `PairRequest` body; `PairedDeviceResponse` with optional `server_id` since v11.3.0; the pairing flow verifies the reported identity against the identity the paired address reports through unauthenticated `GET /api/v1/server/info` before saving the token; 401/403/404/409/422/429/503 typed. |
| `GET /api/v1/auth/devices` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:135` | Returns `[DeviceInfo]`; 401 typed. |
| `DELETE /api/v1/auth/devices/{device_id}` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:142` | 204; 401/403/404/422 typed. |
| `GET /api/v1/sources` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:168` | Returns `[SourceSummary]`; 401/403/503 typed. |
| `GET /api/v1/sources/{source_id}/browse` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:172` | Optional `path`, `limit`, `offset`; `BrowseListing`; 401/403/404/422/503 typed. |
| `GET /api/v1/browse` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:150` | Virtual root listing; optional `limit`, `offset`; `BrowseListing`. |
| `GET /api/v1/browse/{directory_id}` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:184` | Optional `limit`, `offset`; `BrowseListing`; 401/403/404/422/503 typed. |
| `GET /api/v1/media/{media_id}` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:316` | `MediaProbeResult`; 401/403/404/422/503 typed. |
| `GET /api/v1/media/{media_id}/stream` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerPlayer/PlaybackController.swift:602` | Direct-play URL comes from `DirectPlaybackResponse.stream_url`; AVURLAsset adds bearer auth and supports ranges. |
| `GET /api/v1/media/{media_id}/download` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:341` | Original-file request builder; 401/403/404 typed by transfer code. |
| `GET /api/v1/download/{media_id}` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:341` | Deprecated server alias; client intentionally uses the canonical `/media/{media_id}/download` path. |
| `GET /api/v1/thumbnails/{media_id}.jpg` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:334` | JPEG/artwork request builder; 401/403/404/415/422/503 typed. |
| `GET /api/v1/thumbnails/{media_id}` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:334` | Deprecated alias; client intentionally uses the `.jpg` path. |
| `POST /api/v1/playback/session` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:214` | `PlaybackSessionRequest` body; 201 direct/HLS response decoded through a mode envelope; 401/403/404/415/422/429/503 typed. |
| `DELETE /api/v1/playback/{session_id}` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:266` | 204; 401 typed. |
| `GET /api/v1/playback/{session_id}` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:276` | `PlaybackSessionStatus`; 401/404 typed. Initial HLS preparation surfaces `failed`; detached resume polls until the absolute produced position reaches the target or `completed`; paused sessions poll using `expires_in_seconds`; stall handling checks status before failing. 404 is treated as an expired session. |
| `GET /api/v1/playback/{session_id}/master.m3u8` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerPlayer/PlaybackController.swift:602` | AVPlayer loads the returned playlist URL; bearer auth is attached to asset requests, including playlist/segment fetches. |
| `GET /api/v1/playback/{session_id}/stream.m3u8` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerPlayer/PlaybackController.swift:602` | Loaded by AVPlayer from the master playlist; 401/404/502/503 surface through item failure/retry. |
| `GET /api/v1/playback/{session_id}/{segment_name}` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerPlayer/PlaybackController.swift:602` | Loaded by AVPlayer with authenticated asset headers; 401/404/502/503 surface through item failure/retry. |
| `GET /api/v1/subtitles/{media_id}/sidecar/{track_index}.vtt` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:323` | Sidecar URLs are taken from `PlaybackSubtitleTrack.url`; fallback construction is only used when a session omits tracks. |
| `GET /api/v1/subtitles/{media_id}/{track_id}.vtt` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:323` | Embedded-track URL builder and session-advertised URL support; WebVTT decoded by the player. |
| `PUT /api/v1/history/{media_id}` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:275` | `PlaybackProgressUpdate` body; `PlaybackProgressResponse`; 401/403/404/422 typed. |
| `DELETE /api/v1/history/{media_id}` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:304` | 204; 401/404 typed. |
| `GET /api/v1/history` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:289` | Optional `limit`, `offset`; `HistoryListing`; 401 typed. |
| `DELETE /api/v1/history` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:310` | 204; 401 typed. |
| `POST /api/v1/downloads` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:350` | `DownloadCreateRequest` body; 200 reuse and 202 create both decode `DownloadJobResponse`; 401/403/404/415/422/429/503 typed. Since v11.4.0 a `503` with `FFMPEG_UNAVAILABLE` or `DISK_LOW` is an expected create response; the client surfaces it as a readiness loss and refreshes the advertised capabilities. |
| `GET /api/v1/downloads` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:375` | Optional `limit`, `offset`; `DownloadListing`; 401 typed. |
| `GET /api/v1/downloads/{job_id}` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:368` | `DownloadJobResponse`; 401/404/410 typed, with job error metadata preserved. Since v11.4.0 a failed, canceled, or expired job may carry `FFMPEG_UNAVAILABLE` or `DISK_LOW`; the client treats those as readiness loss and refreshes the advertised capabilities. |
| `DELETE /api/v1/downloads/{job_id}` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:408` | 204; 401/404 typed. |
| `GET /api/v1/downloads/{job_id}/file` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:398` | Request builder supports 200/206 and caller-supplied `Range`; 401/404/409/410/416 typed. |
| `POST /api/v1/downloads/{job_id}/acknowledge` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:402` | 204; 401/404/409/410 typed. |

## Schema audit

| Spec item | Status | Client file:line | Notes |
|---|---|---|---|
| `ErrorResponse` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/APIError.swift:58` | Single required `error` member. |
| `ErrorDetail` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/APIError.swift:45` | Required `code`, `message`, always-present nullable `details`. |
| `ValidationError` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/APIError.swift:4` | Required `loc`, `msg`, `type`; extra `input`/`ctx` response fields are ignored. |
| `AudioCapabilities` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/ServerDTOs.swift:15` | Required `containers`, `codecs`. |
| `BrowseItem` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/MediaItem.swift:159` | Required nullable `size_bytes` and `modified_at`; closed kind enum with `.other` fallback is not used for unknown wire values. |
| `BrowseListing` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/MediaSource.swift:21` | All required keys enforced; `limit` is a required non-null `Int` with initializer default `200`. |
| `ClientCapabilities` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:69` | Required codec/container arrays encoded with request. |
| `Quality` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/DownloadJob.swift:28` | Wire values `480p`, `720p`, `1080p`; local `.original` omits the request field and persisted values use internal `p480`/`p720`/`p1080`. |
| `DeviceInfo` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/PairedDevice.swift:4` | Required `id`, `device_name`, Unix `paired_at`, `last_seen_at`. |
| `DirectPlaybackResponse` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:6` | Direct fields required and decoded; mode envelope handles the spec union; see deviation D1. |
| `DownloadCreateRequest` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/DownloadJobDTOs.swift:98` | Required `media_id`; optional `quality` omitted for Original; optional `client_capabilities`. |
| `DownloadJobResponse` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/DownloadJobDTOs.swift:5` | All required nullable fields enforced; timestamps are Unix epoch seconds; closed status enum. |
| `DownloadListing` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/DownloadJobDTOs.swift:90` | Required non-null integer `limit`; full envelope decoded. |
| `HistoryItem` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/HistoryEntry.swift:16` | Required nullable `name`, enum kind, availability, progress and epoch timestamp. |
| `HistoryListing` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/ServerDTOs.swift:269` | Required `items`, `total`, `offset`, non-null `limit`, `has_more`. |
| `HlsPlaybackResponse` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:6` | HLS fields required and decoded; mode envelope handles the spec union; see deviation D1. |
| `MediaProbeResult` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/MediaItem.swift:96` | `format_name` and `duration_seconds` required nullable; required `streams`. |
| `MediaStreamInfo` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/MediaItem.swift:3` | All spec-required nullable fields are present and required on decode. |
| `PairRequest` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/ServerDTOs.swift:249` | Required `pin`, `device_name`. |
| `PairedDeviceResponse` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/ServerDTOs.swift:176` | `id`, `device_name`, `token`, `paired_at`; optional `server_id` since v11.3.0. The client verifies the pairing-reported identity against the identity the paired address reports through unauthenticated `GET /api/v1/server/info` and rejects a conflict before saving the token. |
| `PinResponse` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/ServerDTOs.swift:220` | `pin`, `expires_at`, `expires_in`; optional `server_id` since v11.3.0. |
| `PlaybackProgressResponse` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/HistoryEntry.swift:77` | Required media/progress fields. |
| `PlaybackProgressUpdate` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/ServerDTOs.swift:259` | Position and duration encoded with snake-case conversion. |
| `PlaybackSessionRequest` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:62` | Required `media_id`, `start_seconds`; optional `quality` and `client_capabilities`. Capabilities are omitted when a streaming quality is selected so the server selects HLS; `480p`, `720p`, and `1080p` are used only when the server advertises v6 plus `quality_selection`. |
| `PlaybackSessionStatus` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/PlaybackSessionStatus.swift:6` | Required `session_id`, closed `state` (`starting`, `transcoding`, `completed`, `failed`), `start_seconds`, `produced_seconds`, `target_duration`, `endlist`, `expires_in_seconds`, and nullable `error`. `produced_seconds` is relative to `start_seconds`; used for initial HLS checks, detached resume polling, paused-session keepalive, and stall diagnosis. Since v11.5.0 `error` may carry the encoder failure summary plus a bounded tail of the ffmpeg stderr output; the client surfaces it trimmed and capped at 4,000 characters. |
| `PlaybackSubtitleTrack` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/PlaybackSession.swift:8` | Required nullable language/label/codec; required `id`, closed `kind`, `url`; unknown `kind` cannot occur under the closed spec enum. |
| `ServerEndpoint` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/ServerEndpoint.swift:28` | Wire DTO at `ServerDTOs.swift:142`; URL string, kind, and required label decoded; addresses that are not usable absolute URLs are skipped when candidates are merged (`Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/AdvertisedEndpointMerger.swift:1`). |
| `ServerEndpoints` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/ServerDTOs.swift:177` | Required `server_id`, `endpoints`. |
| `ServerInfo` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/ServerDTOs.swift:56` | Required server identity, version, pairing flags, capability metadata, and audio capabilities. |
| `SourceSummary` | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/MediaSource.swift:4` | Required `id`, `name`; optional nullable description. |

## Enum audit

| Spec enum | Status | Client file:line | Notes |
|---|---|---|---|
| `BrowseItem.kind` (`folder`, `video`, `audio`, `image`, `other`) | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/MediaItem.swift:160` | Closed spec enum; `.other` is a real wire case. Unknown values fail decoding. |
| `DownloadJobResponse.status` (`queued`, `converting`, `ready`, `failed`, `canceled`, `expired`) | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/DownloadJob.swift:4` | Spec marks closed; unknown values fail decoding, matching server persistence-error semantics. |
| `Quality` (`480p`, `720p`, `1080p`) | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/DownloadJob.swift:28` | Closed wire enum; local `.original` is not a wire value and omits the field. Persisted raw values remain `p480`/`p720`/`p1080`. |
| `ServerEndpoint.kind` (`external`, `bonjour`, `lan`) | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/ServerEndpoint.swift:4` | Wire subset supported; extra `manual`/`legacy` cases exist for locally saved candidates only. |
| `PlaybackSubtitleTrack.kind` (`embedded`, `sidecar`) | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/PlaybackSession.swift:9` | Closed spec enum; maps wire value to subtitle loading behavior. |
| `PlaybackResponse.mode` (`direct`, `hls`) | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/PlaybackSession.swift:3` | Discriminator decoded before mode-specific fields; closed spec enum. |
| `PlaybackSessionStatus.state` (`starting`, `transcoding`, `completed`, `failed`) | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/PlaybackSessionStatus.swift:6` | Closed spec enum; unknown states fail decoding. Resume polling and paused keepalive stop on `completed` or `failed`. |
| `HistoryItem.kind` (`folder`, `video`, `audio`, `image`, `other`) | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerCore/HistoryEntry.swift:16` | Reuses the media kind model; required on every history item. |
| Server capability strings | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/ServerDTOs.swift:48` | Raw capability strings are preserved; typed cases cover known values and unknown strings remain usable. |

## Error behaviour audit

| Spec item | Status | Client file:line | Notes |
|---|---|---|---|
| Error envelope on all non-2xx JSON responses | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/LumaBadgerAPIClient.swift:493` | Decodes `ErrorResponse`, retains HTTP status and `Retry-After`. |
| `Retry-After` retention | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/APIError.swift:69` | Numeric seconds and HTTP-date forms are parsed; `APIError.http` exposes the value as `retryAfter`. |
| 401 vs 403 distinction | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/APIError.swift:66` | `isUnauthorized` is 401-only; `isForbidden` is 403-only. Tests cover separation, the v11.5.0 privacy-denial message, and the fallback wording. |
| 404 handling | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/APIError.swift:66` | Preserved for stale-media and missing-resource paths. |
| 409/410/415/416/429/503 handling | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/APIError.swift:66` | Status and envelope preserved; download mapping surfaces queue/full, expired, unsupported, range, and capacity errors. |
| Uppercase download domain codes | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/DownloadJobError.swift:6` | Specialized metadata preserves `QUEUE_FULL`, `FFMPEG_UNAVAILABLE`, and related codes. |
| Conversion-readiness codes | IMPLEMENTED | `Packages/LumaBadgerKit/Sources/LumaBadgerNetwork/ConversionReadiness.swift:1` | `FFMPEG_UNAVAILABLE` and `DISK_LOW` are recognized as readiness loss (`DownloadJobError.swift:41`); other queue, capacity, and conversion codes keep their existing mapping and do not trigger a capability refresh. |

## Implementation checklist

- [x] Shared error envelope, HTTP status semantics, retry metadata.
- [x] Shared server, device, source, browse, media, playback, history, and download models.
- [x] Exact snake-case wire keys and required/nullable handling.
- [x] Closed-enum vs. open-string decoding.
- [x] API client endpoint methods, paths, query parameters, headers, and bodies.
- [x] Direct/HLS playback response handling and authenticated media URLs.
- [x] Repositories, view models, player, and UI call sites updated to the new shapes.
- [x] Wire-format fixtures for models, endpoints, playback, history, and download jobs.
- [x] v11.0.2 `BrowseListing.limit` required non-null `Int`; missing and null values covered by tests.
- [x] v11.1.0 `PlaybackSessionStatus` decoding and `GET /api/v1/playback/{session_id}`.
- [x] v11.3.0 `server_id` decoding for `PairedDeviceResponse` and `PinResponse`, pairing-time identity verification against `GET /api/v1/server/info`, and bookmark identity persistence.
- [x] v11.4.0 conversion-readiness gating: `FFMPEG_UNAVAILABLE` and `DISK_LOW` on job creation, job polling, or a failed, canceled, or expired job trigger a server-info refresh so the advertised capabilities stay current, and the original-file download path stays ungated.
- [x] v11.5.0 privacy denials: a `403` surfaces the server's macOS privacy-denial message verbatim and falls back to Full Disk Access wording, stays distinct from the `401` pairing failure, is classified as a non-retryable `ACCESS_DENIED` download failure, and is no longer masked as an unsupported audio format during playback.
- [x] v11.5.0 encoder failure detail: the encoder failure summary and the bounded ffmpeg stderr tail from `PlaybackSessionStatus.error` and from the HLS playlist `502` are surfaced to the user, trimmed and capped at 4,000 characters.
- [x] `Retry-After` retention on `APIError.http` for numeric and HTTP-date values.
- [x] Detached HLS resume polling with relative produced progress, initial failure check, paused-session keepalive, status-aware stall handling, 10-minute deadline, 404 rebuild-once expiry behavior, and cancellation.
- [x] `swift test --disable-sandbox` passes for all package test targets.

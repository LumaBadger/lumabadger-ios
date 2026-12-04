# API Gap Report — OpenVideo iOS client

- **Contract version:** `11.0.1` (from `contracts/openapi.yaml` `info.version`)
- **Server runtime:** `0.0.1.dev114+gb4237f1aa` (`info.x-server-version`)
- **Previously implemented version:** **UNKNOWN** — `contracts/implementation-status.md`
  does not exist in this repository. Because the baseline is unknown, this report
  evaluates the client against **every** recorded breaking change
  (`2.0.0` → `11.0.1`) rather than only the delta since a recorded version.
- **Method:** Every path/operation and every `components.schemas` entry in
  `contracts/openapi.yaml` was mapped to client code in
  `Packages/OpenVideoKit/Sources`, reading the actual Swift rather than inferring.
  No Swift code was changed in this pass.

## Summary counts

| Scope | Rows | IMPLEMENTED | PARTIAL | DIVERGENT | MISSING | UNSUPPORTED | UNKNOWN |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Endpoints | 33 | 19 | 8 | 3 | 3 | 0 | 0 |
| Schemas | 30 | 11 | 9 | 6 | 3 | 1 | 0 |
| **Total** | **63** | **30** | **17** | **9** | **6** | **1** | **0** |

> Note on counts: the spec has 33 operations (34 minus the `11.0.0` removal of
> `GET /pair`) and 29 named schemas. The schema sweep adds one extra row for the
> `POST /api/v1/playback/session` `201` response union (`oneOf`
> `DirectPlaybackResponse`/`HlsPlaybackResponse`), which is a response-level
> construct rather than a named schema.

### Previously-recorded breaking changes vs. this client

| Contract change | Reaches client code? | Effect |
| --- | --- | --- |
| `2.0.0` unified `{error:{code,message,details}}` envelope | Yes | `ErrorEnvelope` decodes the old flat `error: String`; messages and machine codes are lost. |
| `3.0.0` `PairedDeviceResponse.device_id` → `id` | Yes | `PairResponse` decodes `deviceId`, so `id` is dropped and `deviceID` is nil. |
| `5.0.0` browse → `BrowseListing` (`items`/`total`/`offset`/`limit`) | Yes | `SourceDirectoryListing` still expects `entries`/`next_cursor`; source & directory browse fail to decode. |
| `7.0.0` playback `quality` moved to body, closed enum | Yes | Client sends `quality` as a **query** param; the body omits it, so selection is ignored. |
| `8.0.0` downloads/history listing envelopes + `limit`/`offset` | Partly | `DownloadListing`/`HistoryListing` decode `items` only; pagination ignored. |
| `9.0.0` `DownloadJobResponse.status` closed enum | Partly | Client tolerates valid values via string + `.unknown`; no hard break, schema still partial. |
| `10.0.0` history includes unavailable rows (`name: null`, `available`) | Yes | `HistoryEntry.name: String` is non-optional and `available` is absent; unavailable rows fail to decode. |
| `11.0.0` removed `GET /pair` | No | Client never used `/pair`; it uses `POST /api/v1/auth/pair`. |
| `2.0.1`, `10.0.x`, `11.0.1` | No | Documentation / metadata only; no wire change. |

## Endpoint map

| Spec location | Endpoint | Status | Client file:line | Cause | Action |
| --- | --- | --- | --- | --- | --- |
| `paths./api/v1/server/info.get` | GET /api/v1/server/info | IMPLEMENTED | OpenVideoAPIClient.swift:57 | — | none |
| `paths./api/v1/server/endpoints.get` | GET /api/v1/server/endpoints | IMPLEMENTED | OpenVideoAPIClient.swift:63 | — | none (404 tolerated per AGENTS.md) |
| `paths./api/v1/auth/pin.post` | POST /api/v1/auth/pin | MISSING | — | stale client / loopback-only | none required; see section |
| `paths./api/v1/auth/pair.post` | POST /api/v1/auth/pair | PARTIAL | OpenVideoAPIClient.swift:70 | stale client | decode `id`, `paired_at` |
| `paths./api/v1/auth/devices.get` | GET /api/v1/auth/devices | IMPLEMENTED | OpenVideoAPIClient.swift:77 | — | none |
| `paths./api/v1/auth/devices/{device_id}.delete` | DELETE /api/v1/auth/devices/{device_id} | IMPLEMENTED | OpenVideoAPIClient.swift:84 | — | none |
| `paths./api/v1/sources.get` | GET /api/v1/sources | PARTIAL | OpenVideoAPIClient.swift:101 | stale client | add `read_only` |
| `paths./api/v1/sources/{source_id}/browse.get` | GET /api/v1/sources/{source_id}/browse | DIVERGENT | OpenVideoAPIClient.swift:105 | stale client | use `BrowseListing` + `offset` |
| `paths./api/v1/browse.get` | GET /api/v1/browse | PARTIAL | OpenVideoAPIClient.swift:92 | stale client | add pagination fields/params |
| `paths./api/v1/browse/{directory_id}.get` | GET /api/v1/browse/{directory_id} | DIVERGENT | OpenVideoAPIClient.swift:117 | stale client | use `BrowseListing` + `offset` |
| `paths./api/v1/media/{media_id}.get` | GET /api/v1/media/{media_id} | PARTIAL | OpenVideoAPIClient.swift:214 | stale client | add `attached_pic` |
| `paths./api/v1/media/{media_id}/stream.get` | GET /api/v1/media/{media_id}/stream | IMPLEMENTED | PlaybackSession.url → PlaybackController.swift:176 | — | none (URL consumed from session) |
| `paths./api/v1/media/{media_id}/download.get` | GET /api/v1/media/{media_id}/download | IMPLEMENTED | OpenVideoAPIClient.swift:239 | — | none |
| `paths./api/v1/download/{media_id}.get` | GET /api/v1/download/{media_id} (legacy) | MISSING | — | deprecated alias | none; canonical route used |
| `paths./api/v1/thumbnails/{media_id}.jpg.get` | GET /api/v1/thumbnails/{media_id}.jpg | IMPLEMENTED | OpenVideoAPIClient.swift:232 | — | none |
| `paths./api/v1/thumbnails/{media_id}.get` | GET /api/v1/thumbnails/{media_id} (legacy) | MISSING | — | deprecated alias | none; canonical `.jpg` used |
| `paths./api/v1/playback/session.post` | POST /api/v1/playback/session | DIVERGENT | OpenVideoAPIClient.swift:147 | stale client | `quality` into body; add `start_seconds` |
| `paths./api/v1/playback/{session_id}.delete` | DELETE /api/v1/playback/{session_id} | IMPLEMENTED | OpenVideoAPIClient.swift:176 | — | none |
| `paths./api/v1/playback/{session_id}/master.m3u8.get` | GET .../master.m3u8 | IMPLEMENTED | PlaybackSession.url → PlaybackController.swift:176 | — | none (AVPlayer follows playlist) |
| `paths./api/v1/playback/{session_id}/stream.m3u8.get` | GET .../stream.m3u8 | IMPLEMENTED | PlaybackSession.url → PlaybackController.swift:176 | — | none |
| `paths./api/v1/playback/{session_id}/{segment_name}.get` | GET .../{segment_name} | IMPLEMENTED | PlaybackSession.url → PlaybackController.swift:176 | — | none |
| `paths./api/v1/subtitles/{media_id}/sidecar/{track_index}.vtt.get` | GET sidecar `.vtt` | IMPLEMENTED | PlaybackSession.subtitles (advertised url) | — | none |
| `paths./api/v1/subtitles/{media_id}/{track_id}.vtt.get` | GET embedded `.vtt` | IMPLEMENTED | OpenVideoAPIClient.swift:221 | — | none |
| `paths./api/v1/history/{media_id}.put` | PUT /api/v1/history/{media_id} | IMPLEMENTED | OpenVideoAPIClient.swift:184 | — | none (response discarded; see PlaybackProgressResponse) |
| `paths./api/v1/history/{media_id}.delete` | DELETE /api/v1/history/{media_id} | IMPLEMENTED | OpenVideoAPIClient.swift:202 | — | none |
| `paths./api/v1/history.get` | GET /api/v1/history | PARTIAL | OpenVideoAPIClient.swift:194 | stale client | add pagination fields/params |
| `paths./api/v1/history.delete` | DELETE /api/v1/history | IMPLEMENTED | OpenVideoAPIClient.swift:208 | — | none |
| `paths./api/v1/downloads.post` | POST /api/v1/downloads | PARTIAL | OpenVideoAPIClient.swift:248 | stale client | send `client_capabilities` |
| `paths./api/v1/downloads.get` | GET /api/v1/downloads | PARTIAL | OpenVideoAPIClient.swift:268 | stale client | use envelope + pagination |
| `paths./api/v1/downloads/{job_id}.get` | GET /api/v1/downloads/{job_id} | PARTIAL | OpenVideoAPIClient.swift:261 | stale client | decode all job fields |
| `paths./api/v1/downloads/{job_id}.delete` | DELETE /api/v1/downloads/{job_id} | IMPLEMENTED | OpenVideoAPIClient.swift:295 | — | none |
| `paths./api/v1/downloads/{job_id}/file.get` | GET /api/v1/downloads/{job_id}/file | IMPLEMENTED | OpenVideoAPIClient.swift:285 | — | none |
| `paths./api/v1/downloads/{job_id}/acknowledge.post` | POST /api/v1/downloads/{job_id}/acknowledge | IMPLEMENTED | OpenVideoAPIClient.swift:289 | — | none |

## Schema map

| Spec location | Schema | Status | Client file:line | Cause | Action |
| --- | --- | --- | --- | --- | --- |
| `components.schemas.ErrorResponse` | ErrorResponse | DIVERGENT | ServerDTOs.swift:246 | stale client | decode nested `error` object |
| `components.schemas.ErrorDetail` | ErrorDetail | DIVERGENT | ServerDTOs.swift:246 | stale client | decode `{code,message,details}` |
| `components.schemas.ValidationError` | ValidationError | MISSING | — | stale client | add model (only needed for details) |
| `components.schemas.AudioCapabilities` | AudioCapabilities | IMPLEMENTED | ServerDTOs.swift:19 | — | none |
| `components.schemas.BrowseItem` | BrowseItem | IMPLEMENTED | MediaItem.swift:106 | — | none |
| `components.schemas.BrowseListing` | BrowseListing | DIVERGENT | DirectoryListing.swift:4; MediaSource.swift:96 | stale client | unify on `BrowseListing` |
| `components.schemas.ClientCapabilities` | ClientCapabilities | IMPLEMENTED | OpenVideoAPIClient.swift:24 | — | none |
| `components.schemas.Quality` | Quality | IMPLEMENTED | DownloadJob.swift:29 | — | none (sent as low/medium/high) |
| `components.schemas.DeviceInfo` | DeviceInfo | IMPLEMENTED | PairedDevice.swift:4 | — | none |
| `components.schemas.DirectPlaybackResponse` | DirectPlaybackResponse | PARTIAL | OpenVideoAPIClient.swift:6 | Swift limitation | see Playback response union |
| `components.schemas.DownloadCreateRequest` | DownloadCreateRequest | PARTIAL | DownloadJobDTOs.swift:128 | stale client | add `client_capabilities` |
| `components.schemas.DownloadJobResponse` | DownloadJobResponse | PARTIAL | DownloadJobDTOs.swift:7 | stale client | add missing fields; closed enum |
| `components.schemas.DownloadListing` | DownloadListing | PARTIAL | DownloadJobDTOs.swift:105 | stale client | add pagination; drop bare-array path |
| `components.schemas.HistoryItem` | HistoryItem | DIVERGENT | HistoryEntry.swift:3 | stale client | nullable name; add `available` |
| `components.schemas.HistoryListing` | HistoryListing | PARTIAL | ServerDTOs.swift:242 | stale client | add pagination fields |
| `components.schemas.HlsPlaybackResponse` | HlsPlaybackResponse | PARTIAL | OpenVideoAPIClient.swift:6 | Swift limitation | add `remux`, `audio_only`, `start_seconds` |
| `components.schemas.MediaProbeResult` | MediaProbeResult | IMPLEMENTED | MediaItem.swift:56 | — | none |
| `components.schemas.MediaStreamInfo` | MediaStreamInfo | PARTIAL | MediaItem.swift:3 | stale client | add `attached_pic` |
| `components.schemas.PairRequest` | PairRequest | IMPLEMENTED | ServerDTOs.swift:222 | — | none |
| `components.schemas.PairedDeviceResponse` | PairedDeviceResponse | DIVERGENT | ServerDTOs.swift:192 | stale client | decode `id`/`paired_at` |
| `components.schemas.PinResponse` | PinResponse | MISSING | — | stale client | add model if ever used |
| `components.schemas.PlaybackProgressResponse` | PlaybackProgressResponse | MISSING | — | stale client | add model if response needed |
| `components.schemas.PlaybackProgressUpdate` | PlaybackProgressUpdate | IMPLEMENTED | ServerDTOs.swift:232 | — | none |
| `components.schemas.PlaybackSessionRequest` | PlaybackSessionRequest | DIVERGENT | OpenVideoAPIClient.swift:19 | stale client | `quality` in body; add `start_seconds` |
| `components.schemas.PlaybackSubtitleTrack` | PlaybackSubtitleTrack | PARTIAL | PlaybackSession.swift:8 | stale client | nullable `label`; resolve relative `url` |
| `components.schemas.ServerEndpoint` | ServerEndpoint | IMPLEMENTED | ServerDTOs.swift:158 | — | none |
| `components.schemas.ServerEndpoints` | ServerEndpoints | IMPLEMENTED | ServerDTOs.swift:177 | — | none |
| `components.schemas.ServerInfo` | ServerInfo | IMPLEMENTED | ServerDTOs.swift:59 | — | none |
| `components.schemas.SourceSummary` | SourceSummary | PARTIAL | MediaSource.swift:4 | stale client | add `read_only` |
| `paths./api/v1/playback/session.post` `201` | Playback 201 `oneOf` (Direct/HLS) | UNSUPPORTED | OpenVideoAPIClient.swift:6 | Swift limitation | see Deviations D1 |

---

## Detail: non-IMPLEMENTED endpoints

### POST /api/v1/auth/pair
- **Spec:** `components.schemas.PairedDeviceResponse`, `requestBody` `PairRequest`
- **Endpoint:** POST /api/v1/auth/pair
- **Status:** PARTIAL
- **Client:** `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:70`, `ServerDTOs.swift:192`
- **What differs:** Request body is correct (`pin`, `device_name`). Response decodes `client_token`, `device_name`, plus non-spec `server_name`/`server_id`; it maps device id from `deviceId` (CodingKey `"deviceId"`), but the contract renamed the field to `id` in 3.0.0. `paired_at` is required by the contract but not modeled at all. Result: `PairResponse.id` is never populated from `id`, and `paired_at` is dropped.
- **Cause:** stale client
- **Action:** In `ServerDTOs.swift` `PairResponse`, decode `id` (with `device_id` fallback removed per README rule 4) and add `paired_at: Int`. Update `AppEnvironment.swift:907,944` accordingly.
- **Blast radius:** Pairing flows (`PairingSheet.swift`, `ManualServerSheet.swift`); `ServerBookmark.deviceID` (used to mark the current device in `PairedDevicesViewModel.isCurrentDevice`); "revoke this device" identification.
- **Breaking:** yes (3.0.0)
- **Severity:** should-fix

### GET /api/v1/sources
- **Spec:** `components.schemas.SourceSummary`
- **Endpoint:** GET /api/v1/sources
- **Status:** PARTIAL
- **Client:** `OpenVideoAPIClient.swift:101`, `MediaSource.swift:4`
- **What differs:** Client `MediaSource` decodes only `id` and `name`. The required `read_only` boolean is not modeled, so the client cannot show or honor read-only sources.
- **Cause:** stale client
- **Action:** Add `readOnly: Bool` to `MediaSource` (`MediaSource.swift`) and surface it in the browser/gating.
- **Blast radius:** Browse root (`BrowseViewModel.fetch` root branch), any future upload/edit affordance.
- **Breaking:** no
- **Severity:** nice-to-have

### GET /api/v1/sources/{source_id}/browse
- **Spec:** `components.schemas.BrowseListing` (+ `Limit`/`Offset` params)
- **Endpoint:** GET /api/v1/sources/{source_id}/browse
- **Status:** DIVERGENT
- **Client:** `OpenVideoAPIClient.swift:105` and `:129-145`, `MediaSource.swift:96`, `BrowseViewModel.swift:169`
- **What differs:** Client sends `limit` and a `cursor` query param and decodes `SourceDirectoryListing` with `sourceId`, `directoryId`, `entries`, `nextCursor`. The contract (5.0.0) returns `BrowseListing`: `path`, `parent_path`, nullable `source_id`/`directory_id`, `items` (not `entries`), `total`, `offset`, `limit`, `has_more`. Because `entries` is required by the synthesized `Codable`, decoding a spec-compliant response throws `keyNotFound("entries")`. The `cursor` param is not in the spec; `offset` is.
- **Cause:** stale client
- **Action:** Replace `SourceDirectoryListing` usage with a `BrowseListing` model (`items`, `total`, `offset`, `limit`, `has_more`, `path`, `parent_path`, nullable ids); change `browseIdentifiers` to send `limit`/`offset`; update `BrowseViewModel.apply` (`:181`) to use `has_more`/`offset` and merge `items`. Keep `MediaItem`/`BrowseItem` kind mapping.
- **Blast radius:** Source browsing and directory browsing (`BrowseViewModel`, `FileBrowserView`); network API tests.
- **Breaking:** yes (5.0.0)
- **Severity:** blocker

### GET /api/v1/browse
- **Spec:** `components.schemas.BrowseListing`
- **Endpoint:** GET /api/v1/browse
- **Status:** PARTIAL
- **Client:** `OpenVideoAPIClient.swift:92`, `DirectoryListing.swift:4`
- **What differs:** Client sends only `path` (no `limit`/`offset`) and `DirectoryListing` models only `path`, `parentPath`, `items`. It ignores `source_id`, `directory_id`, `total`, `offset`, `limit`, `has_more`. Values that are present decode, so it is not broken for the fields it reads, but it cannot paginate or address by directory id.
- **Cause:** stale client
- **Action:** Adopt the `BrowseListing` model from the row above for the path route too; add optional `limit`/`offset` parameters.
- **Blast radius:** Path-based browsing (`BrowseViewModel.fetch` path branch).
- **Breaking:** no (additive fields)
- **Severity:** should-fix

### GET /api/v1/browse/{directory_id}
- **Spec:** `components.schemas.BrowseListing`
- **Endpoint:** GET /api/v1/browse/{directory_id}
- **Status:** DIVERGENT
- **Client:** `OpenVideoAPIClient.swift:117`, `MediaSource.swift:96`, `BrowseViewModel.swift:172`
- **What differs:** Same mismatch as the source-browse endpoint: expects `entries`/`nextCursor` and sends `cursor`. A spec-compliant response has `items`/`offset`/`limit`/`has_more`, so decoding fails. Root `BrowseItem.id` is designed to be usable as this path's `directory_id` (4.0.0), but the client's divergent envelope prevents that flow from working.
- **Cause:** stale client
- **Action:** Same unified `BrowseListing` migration; use `offset` pagination.
- **Blast radius:** Directory navigation (`BrowseViewModel`, `FileBrowserView`).
- **Breaking:** yes (5.0.0, plus 4.0.0 root id semantics)
- **Severity:** blocker

### GET /api/v1/media/{media_id}
- **Spec:** `components.schemas.MediaProbeResult` / `MediaStreamInfo`
- **Endpoint:** GET /api/v1/media/{media_id}
- **Status:** PARTIAL
- **Client:** `OpenVideoAPIClient.swift:214`, `MediaItem.swift:3,56`
- **What differs:** `MediaDetails`/`MediaStreamInfo` decode every field except required `attached_pic` (boolean, default false). `rotation_degrees` is modeled as optional `Int?` with default 0 in the initializer but not applied on decode; missing means nil. Everything else matches through `.convertFromSnakeCase`.
- **Cause:** stale client
- **Action:** Add `attachedPic: Bool` to `MediaStreamInfo` and use it to filter attached-picture streams from subtitle/video lists if relevant.
- **Blast radius:** Player metadata (`PlaybackController.loadRemoteSession` `mediaDetails`); subtitle/video stream selection.
- **Breaking:** no
- **Severity:** nice-to-have

### POST /api/v1/playback/session
- **Spec:** `components.schemas.PlaybackSessionRequest` (200/201 response `oneOf`)
- **Endpoint:** POST /api/v1/playback/session
- **Status:** DIVERGENT
- **Client:** `OpenVideoAPIClient.swift:147-174`, request model at `:19`
- **What differs:** The contract puts `quality` in the JSON request body as `Quality` (`low|medium|high|null`, 7.0.0) and defines `start_seconds` (default 0). The client encodes only `media_id` and `client_capabilities` in the body and appends `quality` as a **query parameter** (`?quality=`), and never sends `start_seconds`. The server ignores the unknown query param, so the requested streaming quality is not applied. `client_capabilities` matches the schema.
- **Cause:** stale client
- **Action:** In `OpenVideoAPIClient.swift`: add `quality: Quality?` and `startSeconds: Double` to `PlaybackSessionRequest` (snake_case encode via existing encoder), remove the `quality` query item, and pass a `Quality` enum instead of `String?` down from `PlaybackController`.
- **Blast radius:** Playback quality selection; HLS rendition choice; `PlaybackController.createPlaybackSession` caller (`:142`).
- **Breaking:** yes (7.0.0)
- **Severity:** blocker

### GET /api/v1/history
- **Spec:** `components.schemas.HistoryListing`
- **Endpoint:** GET /api/v1/history
- **Status:** PARTIAL
- **Client:** `OpenVideoAPIClient.swift:194`, `ServerDTOs.swift:242`
- **What differs:** Client sends no `limit`/`offset` and decodes only `items` from `HistoryResponse`, ignoring `total`, `offset`, `limit`, `has_more`. Item shape also diverges (see `HistoryItem`).
- **Cause:** stale client
- **Action:** Add `limit`/`offset` parameters and a `HistoryListing` model; update `PlaybackController` resume lookup (`:161`) which only needs the first page.
- **Blast radius:** History tab/resume; player resume fallback.
- **Breaking:** no (additive), but see `HistoryItem` for the hard break.
- **Severity:** should-fix

### POST /api/v1/downloads
- **Spec:** `components.schemas.DownloadCreateRequest`
- **Endpoint:** POST /api/v1/downloads
- **Status:** PARTIAL
- **Client:** `OpenVideoAPIClient.swift:248`, `DownloadJobDTOs.swift:128`
- **What differs:** `CreateDownloadJobRequest` sends `media_id` and optional `quality` (correctly omitting it for Original). It does not send `client_capabilities`, which the contract allows so the server can decide conversion behavior. `additionalProperties: false` is satisfied.
- **Cause:** stale client
- **Action:** Add optional `client_capabilities` to `CreateDownloadJobRequest` and populate it from `ClientPlaybackCapabilities.appleNative` if the server should use it.
- **Blast radius:** Offline conversion requests (`DownloadManager.startConversion/retryConversion`).
- **Breaking:** no
- **Severity:** should-fix

### GET /api/v1/downloads
- **Spec:** `components.schemas.DownloadListing`
- **Endpoint:** GET /api/v1/downloads
- **Status:** PARTIAL
- **Client:** `OpenVideoAPIClient.swift:268`, `DownloadJobDTOs.swift:105`
- **What differs:** Client sends no `limit`/`offset` and first attempts to decode a bare `[DownloadJobDTO]` (pre-8.0 shape) before an envelope that accepts `jobs`/`downloads`/`items`. It ignores `total`/`offset`/`limit`/`has_more`. It still works against the 8.0+ envelope because `items` is one of the accepted keys, but the bare-array compatibility path violates README rule 4 and pagination is unavailable.
- **Cause:** stale client
- **Action:** Decode `DownloadListing` (`items` + pagination), remove the bare-array fallback, and add `limit`/`offset`.
- **Blast radius:** Downloads tab (`DownloadsTabView`, `DownloadManager`).
- **Breaking:** no for decode, but a cleanup of a shim.
- **Severity:** should-fix

### GET /api/v1/downloads/{job_id}
- **Spec:** `components.schemas.DownloadJobResponse`
- **Endpoint:** GET /api/v1/downloads/{job_id}
- **Status:** PARTIAL
- **Client:** `OpenVideoAPIClient.swift:261`, `DownloadJobDTOs.swift:7`
- **What differs:** Endpoint is called correctly; response decoding omits contract fields (`profile`, `created_at`, `updated_at`, `ready_at`, `file_url`) and accepts unknown `status` values as `.unknown`. See `DownloadJobResponse` schema detail.
- **Cause:** stale client
- **Action:** Complete `DownloadJobDTO`/`DownloadJob` per the schema row.
- **Blast radius:** Polling/status UI for conversion jobs.
- **Breaking:** no (9.0.0 tolerated)
- **Severity:** should-fix

### POST /api/v1/auth/pin
- **Spec:** `components.schemas.PinResponse`
- **Endpoint:** POST /api/v1/auth/pin
- **Status:** MISSING
- **Client:** — (`PairingSheet.swift`, `ManualServerSheet.swift` ask the user for the PIN)
- **What differs:** No client call to issue a PIN, and no `PinResponse` model. The endpoint is **loopback-only**; an iOS client on a separate device cannot reach it. Consumers read the PIN from the server dashboard instead (`PairingSheet.swift:55`).
- **Cause:** stale client / not applicable (loopback-only)
- **Action:** None unless an on-host/iOS-simulator flow is later required; then add `POST /auth/pin` + `PinResponse`.
- **Blast radius:** Pairing UX only.
- **Breaking:** no
- **Severity:** nice-to-have

### GET /api/v1/download/{media_id} (legacy)
- **Spec:** `paths./api/v1/download/{media_id}.get` (`x-hidden`, `deprecated`)
- **Endpoint:** GET /api/v1/download/{media_id}
- **Status:** MISSING
- **Client:** — (canonical `GET /api/v1/media/{media_id}/download` at `OpenVideoAPIClient.swift:239`)
- **What differs:** The deprecated alias is not called. The canonical non-legacy route is implemented and used for offline downloads.
- **Cause:** intentional (deprecated alias)
- **Action:** None; keep using the canonical route.
- **Blast radius:** None.
- **Breaking:** no
- **Severity:** nice-to-have

### GET /api/v1/thumbnails/{media_id} (legacy)
- **Spec:** `paths./api/v1/thumbnails/{media_id}.get` (`x-hidden`, `deprecated`)
- **Endpoint:** GET /api/v1/thumbnails/{media_id}
- **Status:** MISSING
- **Client:** — (canonical `/api/v1/thumbnails/{media_id}.jpg` at `OpenVideoAPIClient.swift:232`)
- **What differs:** The deprecated alias (with ignored `size`) is not called; the canonical `.jpg` route is.
- **Cause:** intentional (deprecated alias)
- **Action:** None.
- **Blast radius:** None.
- **Breaking:** no
- **Severity:** nice-to-have

---

## Detail: non-IMPLEMENTED schemas

### ErrorResponse
- **Spec:** `components.schemas.ErrorResponse`
- **Endpoint:** all (common error envelope)
- **Status:** DIVERGENT
- **Client:** `OpenVideoAPIClient.swift:324,433`, `ServerDTOs.swift:246`
- **What differs:** Contract (2.0.0) is `{"error": {"code": String, "message": String, "details": null | ValidationError[]}}`. Client `ErrorEnvelope` treats `error` as a flat `String?` (`error = try? decodeIfPresent(String.self, forKey: .error)`) and also looks for `message`/`detail`/`code`/`error_code`. Because `error` is now an object, the `String` decode fails and returns nil; the nested `code`/`message` are never read. `APIError.http` therefore loses server messages, and `DownloadJobError` loses domain codes (`QUEUE_FULL`, `FFMPEG_UNAVAILABLE`, …), weakening error classification.
- **Cause:** stale client
- **Action:** Replace `ErrorEnvelope` with a nested decoder (`error: { code, message, details }`) used by both `perform` and `performRaw`; map `error.code`/`error.message` into `APIError`/`DownloadJobError`.
- **Blast radius:** All screens showing server errors; `DownloadManager` error classification at `DownloadManager.swift:223,427`; auth/rate-limit messaging.
- **Breaking:** yes (2.0.0)
- **Severity:** should-fix (functionality still works, but diagnostics degrade)

### ErrorDetail
- **Spec:** `components.schemas.ErrorDetail`
- **Endpoint:** all error responses
- **Status:** DIVERGENT
- **Client:** `ServerDTOs.swift:246-283`
- **What differs:** Required `code`, `message`, `details` are not decoded as an object. `details` (null or `ValidationError[]`) is not modeled at all.
- **Cause:** stale client
- **Action:** Add an `ErrorDetail` model with `code: String`, `message: String`, `details: [ValidationError]?` and decode it inside `ErrorResponse`.
- **Blast radius:** Same as `ErrorResponse`.
- **Breaking:** yes (2.0.0)
- **Severity:** should-fix

### ValidationError
- **Spec:** `components.schemas.ValidationError`
- **Endpoint:** 422 responses
- **Status:** MISSING
- **Client:** —
- **What differs:** No Swift model for `{loc, msg, type, input?, ctx?}`. `input`/`ctx` are untyped JSON. The client therefore cannot surface field-level validation failures.
- **Cause:** stale client
- **Action:** Add a minimal `ValidationError` model (`loc: [JSONValue]`, `msg`, `type`) if 422 details are to be shown; otherwise only decode `ErrorDetail.details` as opaque JSON.
- **Blast radius:** Form/request validation messaging (pairing, media, playback, downloads).
- **Breaking:** no
- **Severity:** nice-to-have

### BrowseListing
- **Spec:** `components.schemas.BrowseListing`
- **Endpoint:** `/sources/{id}/browse`, `/browse`, `/browse/{directory_id}`
- **Status:** DIVERGENT
- **Client:** `DirectoryListing.swift:4`, `MediaSource.swift:96`
- **What differs:** Two incompatible client models. `DirectoryListing` covers `path`/`parentPath`/`items` but omits `source_id`, `directory_id`, `total`, `offset`, `limit`, `has_more`. `SourceDirectoryListing` expects `sourceId`, `directoryId`, required, and `entries`/`nextCursor`, which the contract no longer returns. `BrowseItem` itself maps cleanly to `MediaItem`.
- **Cause:** stale client
- **Action:** Introduce one `BrowseListing` model matching the contract and delete the two divergent shapes and the `cursor` query usage.
- **Blast radius:** All browse screens and navigation; networking tests.
- **Breaking:** yes (5.0.0, 4.0.0 for root ids)
- **Severity:** blocker

### DirectPlaybackResponse
- **Spec:** `components.schemas.DirectPlaybackResponse`
- **Endpoint:** POST /api/v1/playback/session (mode = direct)
- **Status:** PARTIAL
- **Client:** `OpenVideoAPIClient.swift:6-17`
- **What differs:** Client uses one merged `PlaybackSessionResponse` with optional `url`/`streamUrl`/`playlistUrl`/`sessionId`/`videoEncoder`/`subtitles`/`subtitleTracks` rather than a discriminated `DirectPlaybackResponse`. Direct fields (`stream_url`, `duration_seconds`, `resume_position_seconds`, `subtitle_tracks`) are decoded, but `mode` is not validated as `const: "direct"` and a missing `stream_url` merely produces `APIError.decodingFailed`. `subtitle_tracks` is required but the client accepts legacy `subtitles` instead (compat shim).
- **Cause:** Swift limitation (discriminated `oneOf`) — see Deviations D1
- **Action:** After D1 is resolved, decode an explicit direct response type (or validate `mode`).
- **Blast radius:** Playback negotiation.
- **Breaking:** yes (7.0.0 quality; see also request)
- **Severity:** should-fix

### DownloadCreateRequest
- **Spec:** `components.schemas.DownloadCreateRequest`
- **Endpoint:** POST /api/v1/downloads
- **Status:** PARTIAL
- **Client:** `DownloadJobDTOs.swift:128`
- **What differs:** `media_id` + optional `quality` correct; `client_capabilities` not sent.
- **Cause:** stale client
- **Action:** Add optional `client_capabilities`.
- **Blast radius:** Offline conversion.
- **Breaking:** no
- **Severity:** should-fix

### DownloadJobResponse
- **Spec:** `components.schemas.DownloadJobResponse`
- **Endpoint:** POST/GET /downloads, GET /downloads/{job_id}
- **Status:** PARTIAL
- **Client:** `DownloadJobDTOs.swift:7`, `DownloadJob.swift:43`
- **What differs:** Field-by-field: decodes `id`, `media_id`, `status`, `progress`, `size_bytes`, `error_code`, `error_message`, `extension` (as `artifactExtension`, including non-spec `artifact_extension`/`filename` fallbacks), `expires_at`. Missing: `profile` (required), `created_at`, `updated_at`, `ready_at`, `file_url`. `DownloadJob.createdAt` exists but `DownloadJobDTO.model()` never sets it (`:90-101`). `status` is modeled as `String` + `.unknown` + default `"queued"`; the contract is a closed six-value enum. `quality` is decoded although it is not a contract field.
- **Cause:** stale client
- **Action:** Add the five missing fields, populate `createdAt`, and make `status` a closed enum (map unexpected values to an explicit error rather than `.unknown`).
- **Blast radius:** Downloads tab, conversion polling, expiry/ready UI.
- **Breaking:** no for valid jobs (9.0.0 narrowing tolerated)
- **Severity:** should-fix

### DownloadListing
- **Spec:** `components.schemas.DownloadListing`
- **Endpoint:** GET /api/v1/downloads
- **Status:** PARTIAL
- **Client:** `DownloadJobDTOs.swift:105`
- **What differs:** Envelope decodes `items`/`jobs`/`downloads` but ignores `total`, `offset`, `limit`, `has_more`; still has a bare-array compatibility decode. No `limit`/`offset` query support.
- **Cause:** stale client
- **Action:** Model the full envelope and add pagination.
- **Blast radius:** Downloads list.
- **Breaking:** no
- **Severity:** should-fix

### HistoryItem
- **Spec:** `components.schemas.HistoryItem`
- **Endpoint:** GET /api/v1/history
- **Status:** DIVERGENT
- **Client:** `HistoryEntry.swift:3`, `MediaItem.swift:107`
- **What differs:** Contract (10.0.0) requires `available: boolean`, `name: string | null` (null when media is unavailable), and `kind: video|audio|other`. Client `HistoryEntry` has `name: String` (non-optional), no `available`, and `kind: MediaItem.Kind` (adds `folder`/`image`; can still decode `video`/`audio`/`other`). A spec-compliant unavailable row (`name: null`) fails to decode, which can break the entire history response, not just one row.
- **Cause:** stale client
- **Action:** Make `name` optional, add `available: Bool`, add a history-specific kind enum (`video|audio|other`), and handle unavailable rows in the UI. Update `PlaybackController` resume lookup (`:161`) to skip `available == false` if desired.
- **Blast radius:** History tab; player resume fallback; `LocalCacheViewModel` if it consumes history.
- **Breaking:** yes (10.0.0)
- **Severity:** blocker

### HistoryListing
- **Spec:** `components.schemas.HistoryListing`
- **Endpoint:** GET /api/v1/history
- **Status:** PARTIAL
- **Client:** `ServerDTOs.swift:242`
- **What differs:** Only `items` decoded; `total`, `offset`, `limit`, `has_more` ignored and no query params sent.
- **Cause:** stale client
- **Action:** Add the full listing model and pagination.
- **Blast radius:** History tab.
- **Breaking:** no
- **Severity:** should-fix

### HlsPlaybackResponse
- **Spec:** `components.schemas.HlsPlaybackResponse`
- **Endpoint:** POST /api/v1/playback/session (mode = hls)
- **Status:** PARTIAL
- **Client:** `OpenVideoAPIClient.swift:6-17`, `PlaybackSession.swift:39`
- **What differs:** Decodes `mode`, `playlist_url` (as `playlistUrl`), `session_id`, `video_encoder`, `duration_seconds`, `resume_position_seconds`, `subtitle_tracks`. Missing `remux` (required bool), `audio_only` (required bool), and `start_seconds` (required number). These are not surfaced in `PlaybackSession`, so the UI cannot distinguish remux vs transcode or audio-only HLS.
- **Cause:** Swift limitation (merged `oneOf` model) — see Deviations D1
- **Action:** Add `remux`, `audioOnly`, `startSeconds` to `PlaybackSession` and populate from the response.
- **Blast radius:** HLS playback HUD/labels; audio-only server playback.
- **Breaking:** yes (7.0.0 quality request; response additive)
- **Severity:** should-fix

### MediaStreamInfo
- **Spec:** `components.schemas.MediaStreamInfo`
- **Endpoint:** GET /api/v1/media/{media_id}
- **Status:** PARTIAL
- **Client:** `MediaItem.swift:3`
- **What differs:** All fields except required `attached_pic` are modeled (`rotation_degrees` optional vs default 0).
- **Cause:** stale client
- **Action:** Add `attachedPic`.
- **Blast radius:** Media probe consumers.
- **Breaking:** no
- **Severity:** nice-to-have

### PairedDeviceResponse
- **Spec:** `components.schemas.PairedDeviceResponse`
- **Endpoint:** POST /api/v1/auth/pair
- **Status:** DIVERGENT
- **Client:** `ServerDTOs.swift:192`
- **What differs:** Contract requires `id`, `device_name`, `client_token`, `paired_at`. Client decodes `client_token`, `device_name`, `server_name`/`server_id` (not in schema), and maps `device_id` (old) rather than `id`; `paired_at` is missing. Against 3.0.0+ responses, `id` is dropped.
- **Cause:** stale client
- **Action:** Decode `id` and `paired_at`; remove non-contract fields.
- **Blast radius:** Pairing; `ServerBookmark.deviceID`; current-device identification.
- **Breaking:** yes (3.0.0)
- **Severity:** should-fix

### PinResponse
- **Spec:** `components.schemas.PinResponse`
- **Endpoint:** POST /api/v1/auth/pin
- **Status:** MISSING
- **Client:** —
- **What differs:** No model, because the client never issues a PIN (loopback-only endpoint; PIN is read from the dashboard).
- **Cause:** stale client / not applicable
- **Action:** None unless on-host PIN issuance is required.
- **Blast radius:** None.
- **Breaking:** no
- **Severity:** nice-to-have

### PlaybackProgressResponse
- **Spec:** `components.schemas.PlaybackProgressResponse`
- **Endpoint:** PUT /api/v1/history/{media_id}
- **Status:** MISSING
- **Client:** `OpenVideoAPIClient.swift:184` (response discarded via `sendWithoutContent`)
- **What differs:** The request is correct, but the client never decodes the response. It is therefore unaffected by the 6.0.0 `updated_at` type change, but the `completed`/`updated_at` fields are unavailable to the app.
- **Cause:** intentional (response unused) / stale client
- **Action:** Optional: decode the response if the UI needs server-confirmed `completed`/`updated_at`.
- **Blast radius:** None today.
- **Breaking:** no
- **Severity:** nice-to-have

### PlaybackSessionRequest
- **Spec:** `components.schemas.PlaybackSessionRequest`
- **Endpoint:** POST /api/v1/playback/session
- **Status:** DIVERGENT
- **Client:** `OpenVideoAPIClient.swift:19`, `:147-158`
- **What differs:** Body has `media_id` + `client_capabilities` only. `quality` is sent as a query string (not body) and accepts arbitrary `String?`; `start_seconds` is absent. The contract requires `quality` in the body as the shared `Quality` enum or null and defines `start_seconds` (default 0).
- **Cause:** stale client
- **Action:** Match the schema: `quality: Quality?` and `startSeconds: Double` in the JSON body; drop the query param; use the shared enum at the call site.
- **Blast radius:** Playback negotiation, quality selection, HLS rendition.
- **Breaking:** yes (7.0.0)
- **Severity:** blocker

### PlaybackSubtitleTrack
- **Spec:** `components.schemas.PlaybackSubtitleTrack`
- **Endpoint:** playback session responses
- **Status:** PARTIAL
- **Client:** `PlaybackSession.swift:8`
- **What differs:** `id`, `kind`, `language`, `codec`, `url` decode; `kind` is optional vs required. `label` is modeled as non-optional `String` but the contract allows `null`, so a null label fails decoding. `url` is decoded as a `URL` without resolving relative paths against the base URL; a relative advertised URL (spec allows a string URL) would not resolve, though the player primarily uses the server-returned string.
- **Cause:** stale client
- **Action:** Make `label` optional; resolve relative track URLs against the server base URL where they are consumed (`SubtitleOverlayView`/player), per AGENTS.md 4.2.
- **Blast radius:** Captions/subtitle selection; sidecar & embedded subtitle loading.
- **Breaking:** no
- **Severity:** should-fix

### SourceSummary
- **Spec:** `components.schemas.SourceSummary`
- **Endpoint:** GET /api/v1/sources
- **Status:** PARTIAL
- **Client:** `MediaSource.swift:4`
- **What differs:** Missing required `read_only` boolean (default true).
- **Cause:** stale client
- **Action:** Add `readOnly`.
- **Blast radius:** Browse root; read-only source handling.
- **Breaking:** no
- **Severity:** nice-to-have

### Playback 201 response union (`oneOf` Direct/HLS)
- **Spec:** `paths./api/v1/playback/session.post.responses.201.content.application/json.schema`
- **Endpoint:** POST /api/v1/playback/session
- **Status:** UNSUPPORTED
- **Client:** `OpenVideoAPIClient.swift:6-17`
- **What differs:** The contract returns a discriminated `oneOf` (`mode: direct|hls`, different required fields). Swift `Codable` has no native discriminated-union support, so the client collapses both into one lenient struct with optional fields and a fallback URL chain. This is why `remux`/`audio_only`/`start_seconds` and strict `mode` validation are missing. See Deviations D1 for the proposed alternative.
- **Cause:** Swift limitation
- **Action:** Either implement a custom discriminator decoder keyed on `mode` (preferred), or adopt the deviation once accepted.
- **Blast radius:** All playback.
- **Breaking:** yes (7.0.0 quality)
- **Severity:** should-fix

---

## Deviations filed

See `contracts/deviations.md`:
- **D1** — Playback session `oneOf` response is not cleanly expressible in Swift `Codable` (Swift limitation; proposed alternative).
- **D2** — `BrowseListing.limit` is nullable while `DownloadListing.limit`/`HistoryListing.limit` are non-null (spec inconsistency; proposed normalization).

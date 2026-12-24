# LumaBadger Player — Client/Server Compatibility Matrix

Last updated: 2026-12-24

### RC2 verification

Player `1.0.0-rc.2` and Server `1.0.0rc2` retain the RC1 wire contract.
The OpenAPI and TypeScript files match byte for byte. The contract audit
and local test suites passed. End-to-end playback and network switching on
physical devices are still pending.

For a paired bookmark, the Player checks server identity before requesting
sources with the saved token. A timeout, server error or invalid source list
fails that address. A successful empty list is valid. A 401 with no working
alternative requires re-pairing. Optional address discovery runs after
connection and cannot overwrite a later server switch.

This matrix describes what the LumaBadger iOS client supports from a LumaBadger Server, which server capabilities each feature depends on, and how the client degrades when a server is older or missing a capability.

- Canonical wire contract: [`contracts/openapi.yaml`](../contracts/openapi.yaml)
- Implemented contract version: **v11.5.1** (34 operations, 30 component schemas)
- Client-implemented `capability_version`: **6**
- Minimum supported server `capability_version`: **3**

Per-operation client code references live in [`contracts/implementation-status.md`](../contracts/implementation-status.md); the endpoint/schema audit lives in [`contracts/gap-report.md`](../contracts/gap-report.md).

## 1. Version summary

| Item | Value | Source of truth |
|---|---|---|
| Implemented API contract version | v11.5.1 | `contracts/openapi.yaml` |
| Operations implemented | 34 of 34 | `contracts/implementation-status.md` |
| Component schemas implemented | 30 of 30 | `contracts/implementation-status.md` |
| Client-implemented `capability_version` | 6 | `ServerCapabilityCompatibility` |
| Client support floor (`capability_version`) | 3 | `ServerCapabilityCompatibility` |
| Audit result | No PARTIAL, DIVERGENT, MISSING, or open SPEC_ISSUE client items | `contracts/gap-report.md` |

Contract v11.5.1 updates the title and source references only. Discovery uses `_lumabadger._tcp`.

Contract v11.5.0 changes no schema, status code, header, error code, or `capability_version` value. It changes error semantics: the shared `Forbidden` (`403`) response also covers an operating-system privacy denial (for example a launchd-started macOS server that was never granted Full Disk Access and cannot read `~/Movies`), and `PlaybackSessionStatus.error` carries the encoder failure summary plus a bounded tail of the ffmpeg stderr output, with the HLS playlist route returning the same detail under its `502`. The client surfaces the server's privacy-denial message verbatim, keeps `401` (pairing) and `403` (access denied) distinct, and shows the encoder detail trimmed and capped at 4,000 characters.

Contract v11.4.0 changed capability semantics: the server recomputes conversion readiness on every `GET /api/v1/server/info` request and advertises `download_jobs` and `download_quality_renditions` only while ffmpeg and ffprobe are available and the download cache has free disk space above the configured disk buffer. The direct Original-file download capability stays advertised.

## 2. Capability floor and graceful degradation

Features are gated on `capability_version` plus the advertised capability list — never on the server package version.

| Server `capability_version` | Advertised capabilities | Client behavior |
|---|---|---|
| `>= 6` | `quality_selection`, `download_jobs`, `download_quality_renditions` | Full feature set: explicit streaming quality (480p/720p/1080p), server-side conversion downloads at explicit renditions, direct Original downloads, browsing, playback, subtitles, images, history |
| `>= 4`, `< 6` | `download_jobs` (conversion only) | Full feature set except explicit quality selection: conversion downloads and Original downloads work; streaming and conversion quality stay Original-only |
| `>= 4` without `download_jobs` | — | Full feature set except conversion: browse, playback, subtitles, images, and direct Original downloads; conversion controls hidden |
| `3` | — | Browse, direct/HLS playback, subtitles, images, and direct downloads; conversion hidden; non-blocking update notice |
| missing or `< 3` | — | Unsupported: `GET /api/v1/server/info` fails with `APIError.unsupportedServer`; the app shows the server-update screen (`ServerUpdateRequiredView`) with a retry action and issues no unsupported API calls |

Additional degradation rules:

- A capability mismatch records the server's `version` and `capability_version` through `ServerDiagnostics` for support correlation. Tokens and paired URLs are never logged.
- Offline records use the existing `server_id` and `media_id`. A different identity, including after a rename, cannot take over another server's transfers. Older unowned files stay local only. Original and converted downloads require a valid full or resumed response before completion.
- Conversion readiness can disappear between requests. When the server reports `FFMPEG_UNAVAILABLE` or `DISK_LOW` during job creation, polling, or a failed/canceled/expired job, the client refreshes its cached capability list so the UI stops offering conversion. The original-file download path is never gated on conversion readiness.
- A `403` response may be an operating-system privacy denial rather than an authentication problem. The client shows the server's actionable message (which names the binary that needs Full Disk Access), keeps it distinct from the `401` pairing failure, and classifies a download `403` as a non-retryable access-denied failure.
- Explicit streaming quality requires `capability_version >= 6` and `quality_selection`. Explicit download renditions require `capability_version >= 6`, `download_jobs`, and `download_quality_renditions`.
- `GET /api/v1/server/endpoints` returning 404 means "no advertised endpoints," not an error; other failures fall back to the Bonjour host/port, manual addresses, or the last known candidate.

## 3. Supported endpoints

All 34 contract operations are implemented. `Client API` names the Swift API surface in `LumaBadgerAPIClient` (or the player layer where noted).

### Server identity and endpoints

| Method | Path | Client API |
|---|---|---|
| GET | `/api/v1/server/info` | `serverInfo()` |
| GET | `/api/v1/server/endpoints` | `serverEndpoints()` |

### Pairing and devices

| Method | Path | Client API |
|---|---|---|
| POST | `/api/v1/auth/pin` | `issuePairingPin()` |
| POST | `/api/v1/auth/pair` | `pair(pin:deviceName:)` |
| GET | `/api/v1/auth/devices` | `pairedDevices()` |
| DELETE | `/api/v1/auth/devices/{device_id}` | `revokeDevice(id:)` |

### Browsing

| Method | Path | Client API |
|---|---|---|
| GET | `/api/v1/sources` | `sources()` |
| GET | `/api/v1/sources/{source_id}/browse` | `browseSource(...)` |
| GET | `/api/v1/browse` | `browse(...)` |
| GET | `/api/v1/browse/{directory_id}` | `browseDirectory(...)` |

### Media, thumbnails, and direct downloads

| Method | Path | Client API |
|---|---|---|
| GET | `/api/v1/media/{media_id}` | `mediaDetails(mediaID:)` |
| GET | `/api/v1/media/{media_id}/stream` | `PlaybackController` (direct play) |
| GET | `/api/v1/media/{media_id}/download` | `downloadRequest(mediaID:)` |
| GET | `/api/v1/download/{media_id}` | `downloadRequest(mediaID:)` (legacy equivalent) |
| GET | `/api/v1/thumbnails/{media_id}.jpg` | `thumbnailRequest(mediaID:)` |
| GET | `/api/v1/thumbnails/{media_id}` | `thumbnailRequest(mediaID:)` (extensionless equivalent) |

### Playback (HLS)

| Method | Path | Client API |
|---|---|---|
| POST | `/api/v1/playback/session` | `createPlaybackSession(...)` |
| GET | `/api/v1/playback/{session_id}` | `playbackSessionStatus(sessionID:)` |
| DELETE | `/api/v1/playback/{session_id}` | `endPlaybackSession(sessionID:)` |
| GET | `/api/v1/playback/{session_id}/master.m3u8` | `PlaybackController` (HLS playlist) |
| GET | `/api/v1/playback/{session_id}/stream.m3u8` | `PlaybackController` (HLS playlist) |
| GET | `/api/v1/playback/{session_id}/{segment_name}` | `PlaybackController` (HLS segment) |

### Subtitles

| Method | Path | Client API |
|---|---|---|
| GET | `/api/v1/subtitles/{media_id}/sidecar/{track_index}.vtt` | `subtitleURL(mediaID:trackID:)` (sidecar tracks) |
| GET | `/api/v1/subtitles/{media_id}/{track_id}.vtt` | `subtitleURL(mediaID:trackID:)` (embedded tracks) |

Track URLs are used exactly as advertised by the playback session; the client never rebuilds them from stream indices.

### History

| Method | Path | Client API |
|---|---|---|
| PUT | `/api/v1/history/{media_id}` | `updateHistory(...)` |
| GET | `/api/v1/history` | `history(limit:offset:)` |
| DELETE | `/api/v1/history/{media_id}` | `deleteHistoryEntry(mediaID:)` |
| DELETE | `/api/v1/history` | `clearHistory()` |

### Downloads and conversion jobs

| Method | Path | Client API |
|---|---|---|
| POST | `/api/v1/downloads` | `createDownloadJob(...)` — `202` new job, `200` reused active job |
| GET | `/api/v1/downloads` | `downloadJobs(limit:offset:)` |
| GET | `/api/v1/downloads/{job_id}` | `downloadJob(id:)` |
| GET | `/api/v1/downloads/{job_id}/file` | `downloadJobFileRequest(id:)` |
| POST | `/api/v1/downloads/{job_id}/acknowledge` | `acknowledgeDownloadJob(id:)` |
| DELETE | `/api/v1/downloads/{job_id}` | `cancelDownloadJob(id:)` |

Expected download outcomes are handled as normal states: `415` unsupported media, `422` invalid request, `429` queue or device limit with `Retry-After`, `409` artifact not ready, `410` expired, `416` range not satisfiable, and `503` FFmpeg or disk unavailable.

## 4. Playback session reuse

The API has no session lookup or reuse endpoint. `POST /api/v1/playback/session` always creates a new session, and `GET /api/v1/playback/{session_id}` only reports the status of a session whose id the caller already knows. There is no endpoint that lists or resolves a server-side playback session for reuse.

The client therefore reuses a session only within a single `PlaybackController` instance:

- `retry()` and the HLS resume strategies poll the existing session through `GET /api/v1/playback/{session_id}`; they do not open a second session.
- A fresh open always issues `POST /api/v1/playback/session`.
- Session ids are not persisted across app launches, and closing the player issues `DELETE /api/v1/playback/{session_id}`.

## 5. Deliberately unsupported

- Adaptive bitrate and MPEG-DASH playback: post-1.0 server work, not assumed by the client.
- Server-side audio track selection: the server does not expose it, so the client does not surface an audio-track picker.
- Any endpoint, field, enum case, or status code that is not in `contracts/openapi.yaml`.

## 6. Verification

```bash
(cd Packages/LumaBadgerKit && swift test --disable-sandbox)
ruby scripts/contract_audit.rb
```

`scripts/contract_audit.rb` fails when the contract version, audit coverage, or implemented status does not match `contracts/openapi.yaml`; `contracts/AUDIT.md` describes the manual audit steps it cannot prove.

## Client behavior under v11.5.1

The client preserves proxy base paths and follows history pagination for
badges and connected resume. Downloaded playback only uses history from
the owning server. Offline progress is not synchronized. Original video
selection checks container and codecs and requests conversion when support
is uncertain. With no conversion capability, unverified originals require
confirmation. These changes use existing operations and capability flags.

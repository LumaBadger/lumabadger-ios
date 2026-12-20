# OpenVideo iOS Implementation Status — API Contract v11.5.0

Implemented contract version: **v11.5.0** (behavior change over v11.4.0: the server reports macOS privacy denials as `403` with an actionable message, and `PlaybackSessionStatus.error` carries the encoder failure summary plus a bounded tail of the ffmpeg stderr output; no schema, status code, header, error code, or `capability_version` change — it stays at 6)
Last verified: 2026-12-17
Verification: `cd Packages/OpenVideoKit && swift test --disable-sandbox`

All audited endpoints and schemas are implemented by the local Swift client. The published client/server compatibility matrix (implemented contract version, supported endpoints, capability floor, and graceful degradation) is `docs/compatibility-matrix.md`.

Offline storage uses a local composite key for server and media IDs. Only the original media ID goes on the wire. Both download paths validate HTTP 200/206, media type, byte ranges and file length before publication. Legacy transfers cannot be retried against an unidentified server.

Download contract: the download operations in `contracts/openapi.yaml` — job creation (`202` for a new job, `200` for a reused active one), polling, artifact download, acknowledge, and cancel — are canonical. The server repository's `DOWNLOAD_CLIENT.md` is a non-normative companion guide; the client's `contracts/openapi.yaml` copy is byte-identical to the server's (contract v11.5.0). Both create responses are covered by client tests: the `202` new-job response and the `200` reused-active-job response decode into the same `DownloadJob` shape (`Packages/OpenVideoKit/Tests/OpenVideoNetworkTests/DownloadJobTests.swift:93`, `Packages/OpenVideoKit/Tests/OpenVideoNetworkTests/DownloadJobTests.swift:132`).

Capability gating: explicit streaming quality requires `capability_version >= 6` plus `quality_selection`; explicit download renditions require `capability_version >= 6` plus `download_quality_renditions` and `download_jobs`. Older servers show Original-only quality controls. Inside the client, `DownloadQuality` persists `p1080`/`p720`/`p480` and sends only the wire values `1080p`/`720p`/`480p`.

Conversion readiness (v11.4.0): the server advertises `download_jobs` and `download_quality_renditions` only while ffmpeg and ffprobe are available and the download cache has free disk space above the configured disk buffer; the server recomputes that readiness on every `GET /api/v1/server/info` request, and the direct Original-file download capability stays advertised. The client gates offline-conversion controls on the advertised capability list (`Packages/OpenVideoKit/Sources/OpenVideoNetwork/ServerDTOs.swift:111`, `Packages/OpenVideoKit/Sources/OpenVideoCore/DownloadPlan.swift:20`) and refreshes the cached capabilities as soon as the server reports lost readiness with `FFMPEG_UNAVAILABLE` or `DISK_LOW` during job creation, job polling, or a failed, canceled, or expired job (`Packages/OpenVideoKit/Sources/OpenVideoNetwork/ConversionReadiness.swift:1`, `Packages/OpenVideoKit/Sources/OpenVideoNetwork/DownloadJobError.swift:41`, `Packages/OpenVideoKit/Sources/OpenVideoStorage/DownloadManager.swift:24`, `Packages/OpenVideoKit/Sources/OpenVideoUI/AppEnvironment.swift:152`, `Packages/OpenVideoKit/Sources/OpenVideoUI/AppEnvironment.swift:612`). The original-file download path is never gated on conversion readiness.

macOS privacy denials (v11.5.0): the shared `Forbidden` (`403`) response now also covers an operating-system privacy denial — a launchd-started server cannot raise a consent prompt for `~/Desktop`, `~/Documents`, `~/Downloads`, or the Photos library, so the response names the server binary that must be granted Full Disk Access. The client keeps `401` and `403` distinct (`APIError.isUnauthorized` is 401-only, `APIError.isForbidden` is 403-only), surfaces the server's actionable message verbatim through `APIError.message`, and falls back to wording that names the Full Disk Access requirement when the server sends no message (`Packages/OpenVideoKit/Sources/OpenVideoNetwork/APIError.swift:1`). Downloads classify a `403` as a non-retryable `ACCESS_DENIED` failure rather than an authorization failure (`Packages/OpenVideoKit/Sources/OpenVideoStorage/DownloadSupport.swift:1`), and the playback path no longer masks a `403` as an unsupported audio format (`Packages/OpenVideoKit/Sources/OpenVideoPlayer/PlaybackController.swift:1`).

Encoder failure detail (v11.5.0): `PlaybackSessionStatus.error` now carries the encoder failure summary followed by a bounded tail of the ffmpeg stderr output (paths redacted), and the HLS playlist route returns the same detail with its `502`. The client surfaces the status detail for the initial session check, detached resume polling, and paused-session keepalive, and surfaces the `502` body detail on playlist failures; the detail is trimmed and capped at 4,000 characters before it reaches the UI (`Packages/OpenVideoKit/Sources/OpenVideoPlayer/PlaybackController.swift:1`).

Pairing identity: contract v11.3.0 adds `server_id` to `PairedDeviceResponse` and `PinResponse`. The server was confirmed on 2026-12-15 to emit `server_id` on both pairing responses and to keep it stable and consistent across `/api/v1/server/info`, `/api/v1/server/endpoints`, Bonjour TXT, and pairing responses. The client decodes it as optional so pre-v11.3.0 servers still pair, rejects a pairing whose reported identity conflicts with the identity reported by the paired address through unauthenticated `GET /api/v1/server/info`, and stores the resolved identity in the saved bookmark (`Packages/OpenVideoKit/Sources/OpenVideoCore/PairingServerIdentity.swift:1`, `Packages/OpenVideoKit/Sources/OpenVideoUI/AppEnvironment.swift:949`). See `contracts/deviations.md` for the required-versus-optional note.

Unsupported server: when a server reports a missing or below-floor `capability_version`, `GET /api/v1/server/info` fails with `APIError.unsupportedServer` instead of decoding a partial `ServerInfo`. The client decodes the lenient `ServerInfoCompatibilityProbe` first and keeps `ServerInfo.capabilityVersion` required, so the wire contract is unchanged (`Packages/OpenVideoKit/Sources/OpenVideoNetwork/ServerInfoCompatibilityProbe.swift:1`, `Packages/OpenVideoKit/Sources/OpenVideoNetwork/APIError.swift:72`, `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:113`). Pairing and connect both surface the server-update screen with a retry action and issue no unsupported API calls (`Packages/OpenVideoKit/Sources/OpenVideoUI/AppEnvironment.swift:554`, `Packages/OpenVideoKit/Sources/OpenVideoUI/AppEnvironment.swift:661`, `Packages/OpenVideoKit/Sources/OpenVideoUI/Views/ServerUpdateRequiredView.swift:1`).

## Endpoints

| Spec item | Status | Client file:line |
|---|---|---|
| `GET /api/v1/server/info` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:108` |
| `GET /api/v1/server/endpoints` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:113` |
| `POST /api/v1/auth/pin` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:121` |
| `POST /api/v1/auth/pair` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:128` |
| `GET /api/v1/auth/devices` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:135` |
| `DELETE /api/v1/auth/devices/{device_id}` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:142` |
| `GET /api/v1/sources` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:168` |
| `GET /api/v1/sources/{source_id}/browse` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:172` |
| `GET /api/v1/browse` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:150` |
| `GET /api/v1/browse/{directory_id}` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:184` |
| `GET /api/v1/media/{media_id}` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:316` |
| `GET /api/v1/media/{media_id}/stream` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoPlayer/PlaybackController.swift:602` |
| `GET /api/v1/media/{media_id}/download` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:341` |
| `GET /api/v1/download/{media_id}` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:341` |
| `GET /api/v1/thumbnails/{media_id}.jpg` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:334` |
| `GET /api/v1/thumbnails/{media_id}` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:334` |
| `POST /api/v1/playback/session` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:214` |
| `DELETE /api/v1/playback/{session_id}` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:266` |
| `GET /api/v1/playback/{session_id}` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:276` |
| `GET /api/v1/playback/{session_id}/master.m3u8` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoPlayer/PlaybackController.swift:602` |
| `GET /api/v1/playback/{session_id}/stream.m3u8` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoPlayer/PlaybackController.swift:602` |
| `GET /api/v1/playback/{session_id}/{segment_name}` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoPlayer/PlaybackController.swift:602` |
| `GET /api/v1/subtitles/{media_id}/sidecar/{track_index}.vtt` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:323` |
| `GET /api/v1/subtitles/{media_id}/{track_id}.vtt` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:323` |
| `PUT /api/v1/history/{media_id}` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:275` |
| `DELETE /api/v1/history/{media_id}` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:304` |
| `GET /api/v1/history` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:289` |
| `DELETE /api/v1/history` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:310` |
| `POST /api/v1/downloads` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:350` |
| `GET /api/v1/downloads` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:375` |
| `GET /api/v1/downloads/{job_id}` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:368` |
| `DELETE /api/v1/downloads/{job_id}` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:408` |
| `GET /api/v1/downloads/{job_id}/file` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:398` |
| `POST /api/v1/downloads/{job_id}/acknowledge` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:402` |

## Schemas

| Spec item | Status | Client file:line |
|---|---|---|
| `ErrorResponse` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/APIError.swift:58` |
| `ErrorDetail` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/APIError.swift:45` |
| `ValidationError` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/APIError.swift:4` |
| `AudioCapabilities` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/ServerDTOs.swift:15` |
| `BrowseItem` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoCore/MediaItem.swift:159` |
| `BrowseListing` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoCore/MediaSource.swift:21` |
| `ClientCapabilities` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:69` |
| `Quality` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoCore/DownloadJob.swift:28` |
| `DeviceInfo` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoCore/PairedDevice.swift:4` |
| `DirectPlaybackResponse` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:6` |
| `DownloadCreateRequest` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/DownloadJobDTOs.swift:98` |
| `DownloadJobResponse` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/DownloadJobDTOs.swift:5` |
| `DownloadListing` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/DownloadJobDTOs.swift:90` |
| `HistoryItem` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoCore/HistoryEntry.swift:16` |
| `HistoryListing` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/ServerDTOs.swift:269` |
| `HlsPlaybackResponse` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:6` |
| `MediaProbeResult` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoCore/MediaItem.swift:96` |
| `MediaStreamInfo` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoCore/MediaItem.swift:3` |
| `PairRequest` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/ServerDTOs.swift:249` |
| `PairedDeviceResponse` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/ServerDTOs.swift:176` | Optional `server_id` decoded since v11.3.0; the client verifies it against the paired address's `GET /api/v1/server/info` identity before saving the token. |
| `PinResponse` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/ServerDTOs.swift:220` | Optional `server_id` decoded since v11.3.0. |
| `PlaybackProgressResponse` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoCore/HistoryEntry.swift:77` |
| `PlaybackProgressUpdate` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/ServerDTOs.swift:259` |
| `PlaybackSessionRequest` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:62` |
| `PlaybackSessionStatus` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoCore/PlaybackSessionStatus.swift:6` |
| `PlaybackSubtitleTrack` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoCore/PlaybackSession.swift:8` |
| `ServerEndpoint` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoCore/ServerEndpoint.swift:28` |
| `ServerEndpoints` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/ServerDTOs.swift:177` |
| `ServerInfo` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoNetwork/ServerDTOs.swift:56` |
| `SourceSummary` | IMPLEMENTED | `Packages/OpenVideoKit/Sources/OpenVideoCore/MediaSource.swift:4` |

## Client behavior under v11.5.0

The client preserves proxy base paths and follows history pagination for
badges and connected resume. Downloaded playback only uses history from
the owning server. Offline progress is not synchronized. Original video
selection checks container and codecs and requests conversion when support
is uncertain. With no conversion capability, unverified originals require
confirmation. These changes use existing operations and capability flags.

![LumaBadger](docs/assets/lumabadger.png)

# LumaBadger Player (`lumabadger-ios`)

Settings → About shows LumaBadger Player. The Home Screen label is LumaBadger.

For a new installation, pair with
[LumaBadger Server](https://github.com/LumaBadger/lumabadger-server) using a new PIN.
RC1 users can keep their saved servers. When migrating from OpenVideo,
install LumaBadger separately and download media again.

[![iOS CI](https://github.com/LumaBadger/lumabadger-ios/actions/workflows/ci.yml/badge.svg?branch=master)](https://github.com/LumaBadger/lumabadger-ios/actions/workflows/ci.yml)
[![Contract audit](https://github.com/LumaBadger/lumabadger-ios/actions/workflows/contract-audit.yml/badge.svg?branch=master)](https://github.com/LumaBadger/lumabadger-ios/actions/workflows/contract-audit.yml)
[![License: Apache 2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
[![Platform: iOS 17+ / iPadOS 17+](https://img.shields.io/badge/platform-iOS%2017%2B%20%7C%20iPadOS%2017%2B-blue.svg)](LumaBadger.xcodeproj)
[![Swift 6.0](https://img.shields.io/badge/swift-6.0-orange.svg)](Packages/LumaBadgerKit/Package.swift)
[![Architecture diagram](https://gitdiagram.com/diagram-badge.svg)](https://gitdiagram.com/LumaBadger/lumabadger-ios?utm_source=readme&utm_medium=badge)

A modern, native iOS and iPadOS client application written in Swift and SwiftUI for the LumaBadger ecosystem. Built to recreate the speed, simplicity, and direct file browsing of Air Video HD, with native full-screen video and image viewing, background audio streaming, offline downloads with server-side conversion for unsupported formats, in-browser watch progress, and developer support via StoreKit 2 tips.

---

## 1. Product Goals & User Experience

- **Frictionless Discovery:** Automatically discover LumaBadger servers running on the local Wi-Fi network via Bonjour (ZeroConf), with manual entry for remote HTTPS/port-forwarded connections. Pair with a 6-digit PIN and an optional custom device name. Saved servers keep every known Bonjour, LAN, external, and manual address so the client can reconnect from home, a VPN, or another network without pairing again.
- **File-Browser Paradigm:** Browse media files cleanly by folder hierarchy instead of waiting for heavy library scrapes or catalog synchronizations.
- **Universal Player:** Seamlessly play portrait (9:16 mobile videos), landscape (16:9 films/TV), square (1:1), and arbitrary aspect ratios with proper letterboxing/pillarboxing.
- **Full-Screen Image Viewer:** Open images in a native full-screen cover with pinch-to-zoom, paging between images in the folder, and save-to-Photos.
- **Native AVPlayer Controls:** Utilize Apple’s AVFoundation framework for butter-smooth scrubbing, AirPlay 2, Picture-in-Picture (PiP), and native WebVTT subtitle support. Tap the captions button to turn subtitles on or off mid-playback; long-press it to pick a specific track. When a video has no tracks, the captions control is hidden.
- **Audio & Offline Support:** Stream music/audio files with background audio playback and Lock Screen controls; download original media files when AVFoundation supports them, or ask a capable server to convert unsupported containers for offline playback.
- **Progress at a Glance:** Browse marks videos that have never been played and shows a thumbnail progress bar for partially watched videos, so a separate History tab is unnecessary.
- **Zero Paywalls:** All streaming and utility features are free with no feature gating. Includes optional "Buy Me a Coffee" tips via StoreKit 2. The source code is licensed under Apache-2.0; see [License and Contributing](#11-license-and-contributing).

---

## 2. Technical Stack & Frameworks

| Domain | Technology / Framework | Justification |
|---|---|---|
| **Language & UI** | Swift 6 / SwiftUI | Declarative, modern, optimized for iOS 17+ and iPadOS |
| **Media Playback** | `AVFoundation` (`AVPlayer`, `AVPlayerLayer`) | Hardware decoding, low battery usage, AirPlay, PiP |
| **Networking** | `URLSession` + `async`/`await` | Native asynchronous REST operations and byte transfers |
| **API Contract** | `contracts/openapi.yaml` | Server-owned OpenAPI contract; the client implements it and never redefines it |
| **Local Discovery** | `Network.framework` (`NWBrowser`) | Native, robust Bonjour/mDNS service discovery |
| **Offline Storage** | `URLSessionConfiguration.background` + Application Support files | Background downloads and server-converted artifacts resilient to app suspension |
| **Local State** | `GRDB.swift` (SQLite `DatabaseQueue`) | Saved servers, server-scoped offline registry, and conversion job state |
| **Monetization** | `StoreKit 2` | Consumable tipping tokens ("Buy a Coffee", "Year of Coffee") |

---

## 3. Application Architecture

The app adopts an **MVVM + Service Layer** pattern:

```
+--------------------------------------------------------------------------+
| SwiftUI Views                                                            |
|  ├── BrowseTabView (Server discovery/pairing + file browser)             |
|  ├── FileBrowserView (Folder drill-down, thumbnails, progress badges)    |
|  ├── VideoPlayerView (Full-screen AVPlayerLayer, 9:16 / 16:9)            |
|  ├── AudioPlayerView (Now Playing, lock screen controls)                 |
|  ├── DownloadsTabView (Offline transfers, conversion progress, storage)  |
|  ├── SettingsTabView (Connection, quality, cache, history, tips)         |
|  ├── ImageViewerView (Image browsing)                                    |
|  └── TipJarView (StoreKit 2 voluntary contribution sheet)                |
+--------------------------------------------------------------------------+
                                     |
                                     v
+--------------------------------------------------------------------------+
| View Models & Managers                                                   |
|  ├── AppEnvironment (Active server, pairing tokens, Bonjour listener)    |
|  ├── BrowseViewModel (Folder pagination, listings, history/progress)     |
|  ├── PlaybackController (Direct vs HLS negotiation, heartbeat)           |
|  ├── DownloadManager (Background transfers, conversion jobs, pause/resume)|
|  └── TipStore (StoreKit 2 product loader, transaction verification)      |
+--------------------------------------------------------------------------+
                                     |
                                     v
+--------------------------------------------------------------------------+
| Services & Infrastructure                                                |
|  ├── LumaBadgerAPIClient (REST contracts, conversion jobs, auth headers)  |
|  ├── ThumbnailCache / LocalCacheViewModel (Thumbnail + network cache)    |
|  └── OfflineMediaRepository / OfflineStorage (job state, local files)    |
+--------------------------------------------------------------------------+
```

---

## 4. Player & Orientation Engine

Many modern home media libraries feature vertical (9:16) phone videos alongside horizontal (16:9) cinematic videos. The player dynamically conforms to the file's native aspect ratio:

1. **Aspect Ratio Detection:** Queries media metadata endpoint for `width`, `height`, and `rotation` tags prior to playback.
2. **Dynamic Video Gravity:**
   - `.resizeAspect` (Default): Full frame visible with non-destructive black bars.
   - `.resizeAspectFill`: Zoom to fill device viewport (user toggleable).
3. **Full-Screen Orientation:** Browsing happens in whichever orientation the user holds their device. Video opens in a full-screen cover, and all four orientations are supported on iPhone and iPad. The app does not lock orientation, so rotating the device reflows the video:
   - Landscape videos fill the screen as the device rotates.
   - Portrait videos play vertically without forcing landscape orientation.
4. **Subtitles & Controls Overlay:** Subtitle rendering stays positioned inside the safe bounds of the visible frame regardless of aspect ratio. The captions control appears only when the session advertises subtitle tracks; it toggles subtitles on/off with a tap (restoring the last used track, else the first available) and opens the track list on long press. Loading failures surface an on-screen message.

---

## 5. Playback & State Management

- **Resume Rules:**
  - Watched < 30 seconds: Do not trigger resume prompt; start from beginning.
  - Watched 30s to 90%: Display resume prompt with saved timestamp.
  - Watched > 90%: Mark as completed.
- **Proxy connections:** Enter the complete advertised base URL, including any port and prefix, such as `https://media.example.com/lumabadger`.
- **Heartbeat:** Sends a progress update ping (`PUT /api/v1/history/{media_id}`) every 15 seconds, when paused, and upon view dismissal. Updates are serialized so an older request cannot overwrite a newer pause position.
- **Playback Resilience:** Fatal player-item errors, playback-stall notifications, and sustained `waitingToPlayAtSpecifiedRate` periods surface a Retry action that recreates the item at the current position. Before declaring a stall, the player checks session status: server failures surface directly, and ongoing production extends the watchdog at most twice. End of playback is detected from AVPlayerItem notifications and offers Play Again instead of dismissing the screen. Playback activates the shared audio session (video and audio) and deactivates it when the player closes.
- **HLS Resume Preparation:** When the resume target is already inside AVFoundation's advertised seekable range, the player seeks immediately. Otherwise it detaches the item and polls `GET /api/v1/playback/{session_id}` until `start_seconds + produced_seconds` reaches the target or the session reports `completed`. Polls use `clamp(target_duration ?? 2, 1...6)` seconds, and each status GET refreshes the server's session idle timeout. Initial HLS preparation checks status once so an encoder failure is reported before the item attaches. A configurable 10-minute wait deadline leaves the player paused with Retry and Start-from-Beginning actions instead of failing outright. Session status `404` triggers one fresh session rebuild at the same target; a second `404` reports `"The playback session expired. Try again."`. Server `failed` state and `502` fail without retry loops, with an explicit transcoding-failure message when the server sends none; a terminal `failed` session is released so Retry creates a fresh one, and starting or seeking clears a stale resume-wait message. `401` surfaces re-pairing, transient transport failures use bounded exponential backoff, and session creation honors `429 Retry-After`. While paused, the client polls status using `expires_in_seconds` (half the remaining timeout, clamped 1...30 seconds) so an HLS session does not expire; a `404` or `failed` status ends the pause with a retryable error.
- **Progressive HLS Seeking:** During an HLS session that is still being produced, the scrubber is bounded to `AVPlayerItem.seekableTimeRanges`, so seeking only targets segments already advertised by the event playlist. The locally buffered `loadedTimeRanges` are shown separately, all produced history remains seekable, and the full program duration stays visible. The seekable range expands as new segments arrive and unlocks fully when the playlist becomes VOD. Transient empty range snapshots during a playlist refresh retain the last known ranges, so the available and buffered indicators do not flicker or disappear.
- **Playback Negotiation:**
  1. Client sends `POST /api/v1/playback/session`.
  2. Server responds with mode (`direct` or `hls`), playback URL, a `subtitle_tracks` array (embedded and sidecar WebVTT tracks), and resume timestamp. Sidecar tracks use `/api/v1/subtitles/{media_id}/sidecar/{index}.vtt`; embedded tracks use the probe stream index.
  3. Client binds the URL directly to `AVPlayer`.
- **History & Progress:** There is no separate History tab. Browse loads all pages of device history after playback and on revision changes, marking videos with no history entry as "Unplayed" and drawing a thumbnail progress bar for partially watched videos. Clearing history affects only this device on the connected server.
- **Directory Pagination:** Browse endpoints return offset-based pages (`offset`, `limit`, and `has_more`). The client appends the next page as the browser reaches the end and drops duplicate media IDs. The virtual root is built from the complete source list, which is not paginated.
- **Image handling:** Thumbnails and full-screen images are decoded and downsampled off the main thread. The thumbnail cache keeps up to 32 MB in memory and 256 MB on disk, pruning the oldest files, and the shared HTTP cache uses the same 32 MB / 256 MB limits.

---

## 6. Offline Downloads & Server Conversion

- **Downloaded playback:** Resume and progress updates require a connection to the owning server. Disconnected playback starts from the beginning and progress is never queued for later sync.
- **Server ownership:** Downloads belong to the server that provided them. Switching between verified addresses for the same server keeps its downloads. Renaming the server or Mac changes its identity. Old copies stay playable from Downloads, but cannot resume transfers or submit progress through the new identity.
- **Upgrading:** Completed files from versions without server ownership appear as **Local only**. To link a file to a server or restart an unfinished transfer, open Browse on that server and start a fresh download.
- **Verification:** The app checks HTTP status, media type, assembled file size and byte ranges before storing a completed file. It acknowledges converted files only after successful storage.
- **Direct downloads:** With Conversion Quality set to Original, the app checks both container and probed codecs. Incompatible or uncertain video uses conversion when available. Without conversion, an unverified original requires explicit confirmation and known incompatible video is unavailable.
- **Server conversion:** When the source is not playable locally (for example MKV, AVI, or WMV), the client asks the server to convert it if the server advertises `download_jobs` with `capability_version >= 4`. Otherwise the item is shown as "Not Available Offline."
- **Conversion quality:** A separate Conversion Quality setting defaults to Original. Explicit 480p, 720p, and 1080p choices appear only when the server advertises `download_quality_renditions` with `capability_version >= 6`; older servers show Original only. A selected height is a maximum: the server scales larger sources down, may remux or copy smaller compatible sources, and never upscales. An explicit quality applies to all new video downloads, including files AVFoundation could otherwise play, and those downloads use the server's download-job path. Audio and images ignore the setting. The playback Streaming Quality setting is independent. The requested quality is saved with each job so retries reuse it.
- **Job lifecycle:** `POST /api/v1/downloads` creates a job or reuses a ready one. The client polls `GET /api/v1/downloads/{job_id}` every 2 seconds, backing off to 10 seconds, through `queued`, `converting`, `ready`, `failed`, `canceled`, and `expired`.
- **Artifact transfer:** Once ready, the client downloads `GET /api/v1/downloads/{job_id}/file`, resumes with Range requests when possible, verifies the reported size, moves the artifact into Application Support/Downloads, and sends `POST /api/v1/downloads/{job_id}/acknowledge`.
- **Cleanup and retries:** When connected to the owning server, canceling or deleting an unacknowledged job calls `DELETE /api/v1/downloads/{job_id}`. A `410` or expired job is marked failed and offers a fresh conversion; `409` returns to polling; `416` restarts the transfer.
- **Failure handling:** Network, authentication, server-capacity, and device-storage failures are classified into actionable messages instead of raw `NSURLError` text. Interrupted transfers keep their resume data and pause with the reason; a background task that disappears or a completed file missing from disk is detected on the next launch so the user can retry.
- **Storage guard:** Before a direct download starts, the client requires the expected file size plus a 250 MB reserve. Server conversions require the reserve before the job is created, and the exact artifact size is checked again once the job is ready.
- **Network policy:** A Wi-Fi Only setting makes new downloads wait for Wi-Fi. Tasks already running keep their current connection, and paused transfers resume under the policy they started with.
- **Server limits:** `415` unsupported media, `422` invalid request, `429` queue or device limit with `Retry-After`, and `503` FFmpeg or disk unavailable are surfaced with the server's message.
- **Local registry:** `offline_media` stores the job id, server status, conversion progress, expiry, error code, acknowledgment flag, and artifact extension. Converted files are only offered for playback when their final extension is AVFoundation-compatible.

---

## 7. StoreKit 2 Voluntary Contributions

To support open-source development without restricting features:
- Products:
  - `lumabadger.tip.coffee` (Consumable coffee tip)
  - `lumabadger.tip.annual` (Year of Coffee, one-time consumable)
- Both tips are voluntary and never renew. See [local StoreKit testing](docs/release.md#local-storekit-testing).
- Prices are configured in App Store Connect and shown using StoreKit's localized `displayPrice`; the app does not hardcode dollar amounts.
- Strict Rule: **No functional gating.** Every feature (streaming, downloading, transcoding, subtitles) is accessible without payment.

---

## 8. App Navigation Structure

```
TabView
├── Tab 1: "Browse" (NavigationStack)
│   ├── Server Selection / pairing (or auto-connect default)
│   ├── Last visited folder restored on launch
│   ├── Source Directory List (Movies, Home Videos, Audio)
│   └── Folder / File List View (Async thumbnails, unplayed badges, progress bars)
├── Tab 2: "Downloads"
│   └── Offline media manager (conversion progress, storage usage, play, delete)
└── Tab 3: "Settings"
    ├── Streaming quality preferences (Original, 1080p, 720p, 480p; Original-only when unsupported)
    ├── Conversion quality (Original, 1080p, 720p, 480p) when explicit renditions are supported
    ├── Connection details and saved connection addresses
    ├── Saved servers and cache management
    ├── Clear watch history
    ├── "Support LumaBadger" (Tip Jar)
    └── About → Privacy Policy, Support, Third-Party Licenses
```

---

## 9. Server Connections & Address Selection

- **Saved addresses:** A paired server stores its Bonjour service identity, all resolved LAN addresses, and user-added manual addresses. The v1.0 connection contract adds authenticated `GET /api/v1/server/endpoints` results to that candidate set. Bonjour TXT carries only `server_id`, `version`, and `requires_auth`; it does not advertise endpoint URLs. The active address is the one used for the current connection; `baseURL` remains the persisted compatibility field.
- **Context-aware ordering:** `NWPathMonitor` provides the current network context. On a local network, recent successful Bonjour/LAN addresses are preferred; on a non-local or expensive path, external and manual addresses are preferred. Recently failed addresses move to the back, but the client still tries every candidate.
- **Concurrent probes:** Probe saved addresses concurrently. Give the explicitly selected address or, on a local network, the highest-ranked Bonjour or LAN address up to 500 ms from probe launch to succeed. If it fails or the window expires, use the first verified success. Without a preferred address, accept the first verified success immediately. Concurrent connection requests for the same server share one attempt; switching servers cancels the old attempt and discards its late results.
- **Connection checks:** Each identity and authenticated source check has a four-second request timeout and a six-second resource limit. The 500 ms preference window only affects which verified result wins. Address discovery continues after connection.
- **Identity before token:** Before sending the saved pairing token to any address, the client probes the server's unauthenticated server-info payload and compares its stable `serverId`. A mismatch rejects that candidate. A `401` from the paired API marks the server as needing re-pairing; the client never silently downgrades HTTPS to HTTP.
- **Pairing identity check:** `POST /api/v1/auth/pair` reports the issuing server's `server_id` (contract v11.3.0). The client compares it with the identity the same address reports through unauthenticated `GET /api/v1/server/info` and rejects a pairing whose identities conflict, then stores the resolved identity with the saved server. A missing identity on either side is not a conflict, and a previously stored identity never blocks re-pairing after a server identity change.
- **Refresh without polling:** When the app becomes active, the network path changes, or a connection attempt fails, the client re-resolves the saved Bonjour service and merges any new LAN addresses whose `serverId` matches. It does not run arbitrary periodic background polling; iOS does not guarantee it.
- **Settings management:** Connection Addresses lets the user select, add, edit, or remove a saved address without re-pairing. Changing the active address reconnects through the normal identity-checked flow, so the existing pairing token remains valid.
- **Server endpoint contract:** The full wire contract is [`contracts/openapi.yaml`](contracts/openapi.yaml) (currently v11.5.1), with implementation status in [`contracts/implementation-status.md`](contracts/implementation-status.md) and the published client/server matrix in [`docs/compatibility-matrix.md`](docs/compatibility-matrix.md). Bonjour TXT advertises only `server_id`, `version`, and `requires_auth`; endpoint URLs must never be exposed on an unauthenticated route. After pairing, the client refreshes candidates from authenticated `GET /api/v1/server/endpoints`, which returns `{"server_id":"...","endpoints":[{"url":"...","kind":"external|bonjour|lan","label":"..."}]}`. The client verifies `server_id` before sending any bearer token and tries the returned URLs in order. HTTP 404 means “no advertised endpoints,” not an error; other failures fall back to the Bonjour host/port, manual address, or last known candidate.

---

## 10. API Contract

The server owns the canonical wire contract at [`contracts/openapi.yaml`](contracts/openapi.yaml). The iOS client implements that contract; it does not define or extend the API locally. The currently implemented version is **v11.5.1**. This revision changes branding and source references only. Capability version remains 6.

The download job contract — job creation (`202` for a new job, `200` for a reused active one), polling, artifact download, acknowledge, and cancel — is defined by the download operations in `contracts/openapi.yaml`. The server repository's `DOWNLOAD_CLIENT.md` is a non-normative companion guide, not the contract.

- [`docs/compatibility-matrix.md`](docs/compatibility-matrix.md) publishes the client/server compatibility matrix: implemented contract version, supported endpoints, capability floor, and graceful degradation.
- [`contracts/CHANGELOG.md`](contracts/CHANGELOG.md) lists contract versions and breaking changes.
- [`contracts/gap-report.md`](contracts/gap-report.md) maps every operation, schema, enum, shared parameter, and error response to the Swift code.
- [`contracts/implementation-status.md`](contracts/implementation-status.md) records the implemented version with file:line references.
- [`contracts/deviations.md`](contracts/deviations.md) records unresolved spec ambiguities and proposed server changes.
- [`contracts/README.md`](contracts/README.md) defines the contract workflow and rules.

When `contracts/openapi.yaml` changes, read the changelog, re-run the gap audit, implement all client-side gaps in dependency order, update the status documents, and run the test suite. The projects are pre-1.0, so outdated shapes are replaced in place. Do not add compatibility shims, deprecated aliases, fallback keys, or dual-decoding paths. Unknown enum values decode only where the contract explicitly keeps the enum open; error responses use the typed `APIError` envelope and preserve HTTP status semantics.

## 11. License and Contributing

- **License:** The source is licensed under the [Apache License 2.0](LICENSE). The [NOTICE](NOTICE) and [third-party notices](THIRD_PARTY_NOTICES.md) list attribution, including GRDB.swift (MIT). Read the bundled notices offline in **Settings → About → Third-Party Licenses**.
- **Trademarks:** Apache-2.0 covers the code and original artwork. Avoid implying endorsement. See [TRADEMARK.md](TRADEMARK.md).
- **Contributing:** Contributions are accepted under the inbound Apache-2.0 license and require a Developer Certificate of Origin sign-off (`git commit -s`). See [CONTRIBUTING.md](CONTRIBUTING.md).
- **Security:** Report vulnerabilities privately as described in [SECURITY.md](SECURITY.md).
- **Community:** Participation follows the [Contributor Covenant](CODE_OF_CONDUCT.md).




## Release and support

[Changelog](CHANGELOG.md) · [Security](SECURITY.md) · [Privacy](https://lumabadger.org/privacy/) · [Support](https://lumabadger.org/support/) · [Unsigned builds and release setup](docs/release.md)

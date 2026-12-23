# AGENTS.md — Guidelines for AI Coding Agents (`lumabadger-ios`)

This repository contains the native iOS and iPadOS client for **LumaBadger**, an open-source personal media streaming client built as a modern spiritual successor to Air Video HD. It connects to a LumaBadger Server instance (over local Bonjour discovery or remote HTTPS), browses media via a virtual file browser, plays video full screen in any orientation, presents images full screen, plays audio via AVFoundation, shows unplayed and in-progress state directly in the browser, downloads original media for offline playback, requests server-side conversion for unsupported media when the server advertises the capability, and supports voluntary tips via StoreKit 2.

---

## 1. Core Architectural Tenets (Do Not Deviate)

1. **Thin `.xcodeproj` App Shell:** The Xcode project (`LumaBadger.xcodeproj`) must remain a thin host target responsible only for the main `@main` entry point, app delegate / scene lifecycle, app icon assets, signing, and top-level capabilities (Audio background mode, Network entitlements).
2. **Modular Domain Logic via Swift Packages:** Core domain logic (networking, media models, file browser state, playback orchestration, offline persistence) must live in modular Swift Package targets (e.g., local package `LumaBadgerKit` or multi-package targets). Domain logic and tests must compile and test cleanly via Swift Package Manager commands without requiring a full simulator app build.
3. **Swift 6 Strict Concurrency:** The codebase enforces full Swift 6 language mode. All async boundaries must strictly adhere to data isolation rules:
   - UI layer and view models bound to `@MainActor`.
   - Models crossing actor boundaries must conform to `Sendable`.
   - Use structured concurrency (`async`/`await`, `TaskGroup`, `AsyncStream`); avoid unstructured `Task { }` unless attaching to a SwiftUI view lifecycle `.task`.
4. **Codec Strategy (Server Does the Heavy Lifting):** Do not pull in bulky third-party software decoders (like VLCKit, FFmpegKit, or MobileVLCKit) into the client. AVFoundation natively handles MP4, M4V, MOV, H.264, HEVC, AAC, MP3, ALAC, WAV, and WebVTT. Incompatible formats (MKV, AVI, WMV, FLAC, Opus) are transcoded or remuxed to HLS / MP4 on the fly by the LumaBadger server. For offline use, request the server's conversion-and-download job instead of adding a decoder. The client should remain lightweight and rely on Apple frameworks.
5. **Zero Feature Gating:** StoreKit 2 tips are 100% voluntary. No streaming, downloading, transcoding, or audio playback features may be gated behind a tip.
6. **Fix Server Issues in the Server:** If a problem appears to be explicitly a server issue (for example, an incorrect `Content-Type`, status code, range response, transcoding output, or missing API field), do not mask it with a client workaround. Report the problem and the specific server change required instead. Implement client-side changes only for client defects or when the user explicitly asks for a client workaround.
7. **Stop Before Workarounds for Missing Server Capability:** When a requested behavior cannot be implemented correctly with the current server API, stop before changing code. State the current API behavior, the missing capability, and the server change required, then wait for direction. In particular:
   - Do not emulate server-owned shared state (watch history and progress, playlists, favorites, metadata, playback sessions) with local shadow state such as timestamps, tombstones, blocklists, or cached copies. A local-only substitute is allowed only when the user explicitly requests a local-only feature and accepts its limitations.
   - Treat every clear, delete, or reset action as server-wide or shared-scope unless the server API proves otherwise. Do not narrow or otherwise change the meaning of a destructive action in the client without explicit approval.
   - Treat a workaround that changes user-visible scope or behavior as a product decision: ask first; do not implement it and explain afterward.
   - If the server repository or API contract cannot be inspected, report that limitation instead of guessing at scope or inventing an endpoint.
8. **Canonical API Contract:** `contracts/openapi.yaml` is the authoritative wire contract, owned by the server. Do not invent endpoints, fields, enum cases, or status codes. Read `contracts/CHANGELOG.md` for breaking changes, keep `contracts/implementation-status.md` current, record ambiguities in `contracts/deviations.md`, and keep `contracts/gap-report.md` as the endpoint/schema audit. The projects are pre-1.0: replace outdated client shapes in place with no compatibility shims or dual-decoding paths.

---

## 2. Technology Stack & Tooling Commands

- **Language:** Swift 6.0+ (Strict Concurrency Enabled)
- **Deployment Target:** iOS 17.0+ / iPadOS 17.0+
- **UI Framework:** SwiftUI with the Observation framework (`@Observable`)
- **Media Engine:** `AVFoundation`, `AVKit`, `MediaPlayer` (`MPNowPlayingInfoCenter`, `MPRemoteCommandCenter`)
- **Networking & Discovery:** `URLSession` + `Network.framework` (`NWBrowser` for Bonjour)
- **Local Persistence:** Raw SQLite via **`GRDB.swift`** (type-safe, high-performance SQLite toolkit)
- **In-App Purchases:** `StoreKit 2`

### Deterministic Commands for Agents

Run these commands to verify builds and test runs before finalizing tasks:

```bash
# 1. Run package tests (fast, headless, no simulator launch required).
(cd Packages/LumaBadgerKit && swift test)

# If SwiftPM's sandbox cannot run on the host
# (sandbox_apply: Operation not permitted), add --disable-sandbox.
(cd Packages/LumaBadgerKit && swift test --disable-sandbox)

# 2. Build the iOS app for the Simulator.
xcodebuild build \
  -project LumaBadger.xcodeproj \
  -scheme LumaBadger \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath .build/DerivedData

# 3. If xcodebuild fails with "sandbox-exec: sandbox_apply: Operation not
#    permitted", the command is running inside a sandbox that denies nested
#    sandbox creation. Run the xcodebuild command from Terminal.app or Xcode.
#    In a restricted agent environment, compile the package (including
#    UIKit-only UI) for the simulator instead.
(cd Packages/LumaBadgerKit && \
  SDK=$(xcrun --sdk iphonesimulator --show-sdk-path) && \
  swift build --disable-sandbox --triple arm64-apple-ios17.0-simulator \
    -Xswiftc -sdk -Xswiftc "$SDK" -Xcc -isysroot -Xcc "$SDK")

# The Xcode scheme has no app/UI test target; package tests are the
# automated test suite. Do not claim xcodebuild test covers UI behavior.
```

Do not change `xcode-select`, developer settings, or sandbox policy to work around a nested-sandbox denial. Use Terminal.app, Xcode, or a macOS CI runner for app-level `xcodebuild`.

## 3. Repository & Package Layout

```text
lumabadger-ios/
├── LumaBadger.xcodeproj          # Thin shell project (App target, Info.plist, Entitlements)
├── AGENTS.md                    # This instruction file
├── README.md                    # Architecture and product summary
├── ROADMAP.md                   # Release roadmap and compatibility inputs
├── contracts/                   # Server-owned API contract and client audit
│   ├── openapi.yaml             # Canonical wire contract (source of truth)
│   ├── CHANGELOG.md             # Contract versions and breaking changes
│   ├── README.md                # Contract workflow and rules
│   ├── gap-report.md            # Endpoint/schema implementation audit
│   ├── implementation-status.md # Implemented contract version and file map
│   └── deviations.md            # Open spec ambiguities and server requests
├── docs/                        # Published project documentation
│   └── compatibility-matrix.md  # Client/server compatibility matrix (contract version, endpoints, capability floor, degradation)
├── LumaBadger/                   # App Shell Source
│   ├── App/
│   │   ├── LumaBadgerApp.swift   # @main entry point; boots LumaBadgerKit
│   │   └── RootTabView.swift    # 3-tab top-level navigation container
│   ├── Assets.xcassets          # App icons, accent colors
│   └── LumaBadger.entitlements   # Network access, background modes
└── Packages/
    └── LumaBadgerKit/            # Core Local Swift Package containing domain modules
        ├── Package.swift
        ├── Sources/
        │   ├── LumaBadgerCore/   # Domain models (Media, Source, PlaybackSession, DownloadJob, Sendable types)
        │   ├── LumaBadgerNetwork/# APIClient, Bonjour discovery, download job DTOs
        │   ├── LumaBadgerStorage/# GRDB migrations, downloads, conversion jobs, bookmarks, tokens
        │   ├── LumaBadgerPlayer/ # PlaybackController, NowPlayingController, WebVTT parsing
        │   └── LumaBadgerUI/     # SwiftUI tabs, browser, players, settings, tip jar, view models
        └── Tests/
            ├── LumaBadgerCoreTests/
            ├── LumaBadgerNetworkTests/ # Mock URLProtocol tests (offline API tests)
            ├── LumaBadgerStorageTests/ # In-memory GRDB tests
            └── LumaBadgerPlayerTests/  # Resume, transport, and WebVTT tests
```

## 4. Coding Standards & Conventions

### 4.1 Observation & SwiftUI

- Use the modern @Observable macro for view models instead of the legacy ObservableObject / @Published.
- Inject dependencies via standard initializer injection or SwiftUI .environment values.
- Never place network calls, database queries, or AVPlayer manipulations directly inside SwiftUI view bodies. Delegate all actions to @MainActor @Observable view models.

### 4.2 Media Player & Orientation Handling

The player must handle vertical video (9:16), horizontal video (16:9), and square video (1:1) gracefully:
- Wrap AVPlayerLayer via a SwiftUI UIViewRepresentable to dynamically set videoGravity:
  - .resizeAspect (Default): Shows the entire video without cropping.
  - .resizeAspectFill: Zooms to fill screen on user toggle.
- Present video playback in a full-screen cover (audio remains a sheet). All four orientations are declared in `Info.plist`; do not lock the app to landscape. Let portrait videos play vertically and landscape videos fill the screen as the device rotates.
- Subtitle overlays (WebVTT) must be pinned relative to the letterboxed video display rect, not floating outside the visible frame.
- The player’s captions control must toggle subtitles on/off during a session: tapping turns them off when visible, or restores the last selected track (falling back to the first advertised track) when turning them on. Long-pressing reveals the per-track list. Keep caption state off and surface an on-screen message when a track fails to load.
- Decode subtitle tracks from the playback session’s required `subtitle_tracks` array. Use each track’s advertised `url` verbatim so sidecar tracks (`/api/v1/subtitles/{media_id}/sidecar/{index}.vtt`) and embedded tracks both work; resolve relative URLs against the server base URL. Do not rebuild sidecar URLs from stream indices, and do not add fallback keys the contract does not define.
- Hide the captions control entirely when the playback session reports no subtitle tracks.
- Do not expose an audio-track picker: the server does not support audio track selection, so AVPlayer’s exposed audible options must not be surfaced in the player UI.
- During HLS playback of a session that is still being produced, bound scrubbing to `AVPlayerItem.seekableTimeRanges` (the segments advertised so far), show locally buffered `loadedTimeRanges` separately, and keep the full duration visible. Never issue a seek beyond the advertised end while transcoding is active; expand the range as segments arrive and unlock the full duration when the playlist becomes complete. AVFoundation may emit an empty range snapshot while refreshing a playlist; retain the last non-empty snapshot for display until a new non-empty snapshot arrives, and do not treat an empty snapshot as deletion of active buffer.
- HLS resume uses two strategies. Strategy A seeks immediately when the resume target is already inside the advertised seekable range. Strategy B detaches the player item, pauses, and polls `GET /api/v1/playback/{session_id}` until `start_seconds + produced_seconds` reaches the target or `state == completed`, then attaches and seeks. Poll cadence is `clamp(target_duration ?? 2, 1...6)` seconds, and status GETs refresh the server session idle timeout. Status GETs also provide `target_duration` to the stall watchdog when available.
- Bound strategy B with a configurable `resumeWaitDeadline`, default 600 seconds (10 minutes). On deadline expiry, leave the player paused at the start and expose Retry and Start-from-Beginning rather than marking playback failed.
- Treat status `404` as an expired session: rebuild once at the same resume target, and on a second `404` fail with `"The playback session expired. Try again."`. `state == failed` and HTTP `502` fail without retry loops; `401` surfaces an authentication/re-pair error; transport failures use bounded exponential backoff; session-create `429` honors `Retry-After` with bounded retries; attach/readiness waits are time-bounded. Initial HLS preparation checks the session status once so an encoder failure is reported immediately. Cancel, `finish()`, explicit play/seek, session replacement, and stale-media recovery must invalidate resume polling through a generation guard.
- While an HLS session is paused, poll `GET /api/v1/playback/{session_id}` to keep it alive. Poll at half of `expires_in_seconds`, clamped 1...30 seconds. A `404` or `failed` status ends the pause with a retryable error; stop keepalive when playback starts, playback ends, the session is replaced, or the player closes.

### 4.3 Background Audio & Now Playing

- When playing audio files (MP3, M4A, WAV, etc.), configure the AVAudioSession:

  try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
  try AVAudioSession.sharedInstance().setActive(true)

- Publish current track information to MPNowPlayingInfoCenter.default().nowPlayingInfo.
- Wire playback commands (play, pause, toggle, skip) to MPRemoteCommandCenter.shared().
- Activate the `.playback` audio session for video as well as audio, and deactivate it with `.notifyOthersOnDeactivation` when the player closes.
- Observe `AVPlayerItem.status == .failed`, `AVPlayerItemFailedToPlayToEndTime`, and `AVPlayerItemPlaybackStalled` to surface a retry path. Also run the same dynamic watchdog when the item remains in `waitingToPlayAtSpecifiedRate`, so an HLS event playlist that stops advancing cannot idle indefinitely without a retry path. Before failing a stall, check the playback session status: report `failed`/`404` server errors directly, and extend the watchdog (at most twice) while `start_seconds + produced_seconds` keeps advancing. Detect end of playback with `AVPlayerItemDidPlayToEndTime`, not by comparing the clock to the duration.
- Serialize history heartbeats so an older in-flight update cannot overwrite a newer pause or dismissal position.

### 4.4 Persistence with GRDB.swift

- Maintain a single shared `DatabaseQueue` owned by `AppDatabase` inside LumaBadgerStorage.
- Register every schema change in `AppDatabase.migrator` using `DatabaseMigrator`; never mutate the schema ad hoc.
- The current schema includes `server_bookmarks` (saved servers, device identity) and `offline_media` (download state, resume data, conversion job id/status/progress/expiry/error/acknowledgment/artifact extension/requested quality).
- Use parameterized queries or GRDB's query builder. In tests, initialize SQLite using in-memory databases (DatabaseQueue()).

### 4.5 Offline Downloads & Conversion Jobs

- Use URLSessionConfiguration.background(withIdentifier: "org.lumabadger.downloads").
- Save completed media files into the application’s Application Support/Downloads/ directory (not Caches/ or temporary folders that iOS can purge).
- Direct downloads store the server's original file; offline playback still depends on AVFoundation supporting the source container and codecs.
- For unsupported containers, use server-side conversion only when `ServerInfo.supportsDownloadJobs` is true. That requires `capability_version >= 4` and the `download_jobs` capability. Do not add third-party decoders or pretend an unplayable file is playable.
- Conversion flow: `POST /api/v1/downloads` creates a job (`202`) or reuses a ready one (`200`); poll `GET /api/v1/downloads/{job_id}`; download `GET /api/v1/downloads/{job_id}/file`; acknowledge with `POST /api/v1/downloads/{job_id}/acknowledge`; cancel with `DELETE /api/v1/downloads/{job_id}`.
- Poll every 2 seconds and back off to 10 seconds. Handle `409` by resuming polling, `410` as expired and offer a fresh conversion, and `416` by restarting the artifact transfer.
- Use the separate Conversion Quality setting for conversion jobs, defaulting to Original. Original omits the quality field; High, Medium, and Low send `high`, `medium`, and `low`. Keep it independent of the playback Streaming Quality setting.
- The artifact may have a different extension than the source. Persist `artifact_extension` and gate playback on the final extension.
- Persist job id, server status, job progress, expiry, error code, acknowledgment, and the requested conversion quality in `offline_media` (schema v8). Acknowledge only after the artifact is moved into place and its size is verified.
- Surface server limits: `415` unsupported media, `422` invalid request, `429` queue or device limit with `Retry-After`, and `503` FFmpeg or disk unavailable.
- Mark downloaded files with URLResourceValues.isExcludedFromBackupKey = true to respect Apple storage guidelines.
- Classify transfer failures: map network, authentication, rate-limit, server-capacity, and out-of-space errors to actionable messages and stable `error_code` values. Preserve resume data on interrupted transfers and pause with the reason instead of discarding progress.
- Guard local storage before starting a transfer: require the expected size plus a 250 MB reserve, and recheck the server-reported artifact size before downloading a converted file.
- Apply the Wi-Fi Only preference to newly created download requests with `allowsCellularAccess`; do not reconfigure the background session after it is created. Running tasks keep their original policy.
- On launch, mark active downloads without a live URLSession task as paused and mark completed records whose files are missing as failed with `FILE_MISSING` so the UI can offer a retry.

### 4.6 StoreKit 2 Guidelines

- Use the Product.products(for:) async API to fetch the voluntary support products:
  - lumabadger.tip.coffee (one-time consumable, $9.99)
  - lumabadger.tip.annual (one-time consumable, $99)
- Prices are configured in App Store Connect and shown via StoreKit's localized `displayPrice`. Never hardcode a price in UI.
- Both products are voluntary consumables. Neither renews or grants an entitlement.
- These products never unlock features, content, or server access. Do not add paywalls or entitlement checks for them.
- Verify transactions via VerificationResult.verified(let transaction).
- Finish all transactions explicitly: await transaction.finish().
- Display a clear acknowledgment screen thanking the user without enabling extra features or paywalls.

### 4.7 Server Connection Addresses

- Keep `ServerBookmark.baseURL` synchronized with the active `ServerEndpoint`. The endpoint list is the source of truth for candidate addresses; persisted bookmark JSON includes the Bonjour service name and domain.
- Preserve every discovered address kind: Bonjour hostname, resolved LAN IPs, authenticated endpoint-API URLs, user-added manual URLs, and legacy single-address bookmarks.
- Use `ServerEndpointSelection` and the `NWPathMonitor` context when ordering candidates. Do not enforce a fixed Bonjour → LAN → DNS order and do not silently downgrade HTTPS to HTTP.
- Probe unauthenticated `serverInfo()` and compare `serverId` before sending a saved pairing token to a candidate. A mismatch rejects the candidate; `401` from the paired API requires re-pairing. Never send a token to a candidate while the paired `serverId` is unknown.
- Pairing reports the issuing server's `server_id` since contract v11.3.0. Compare it with the identity the paired address reports through unauthenticated `GET /api/v1/server/info` and reject a conflicting pairing before saving the token. A missing identity on either side is not a conflict, and the stored bookmark identity never blocks re-pairing after a server identity change.
- Bonjour TXT is fixed to `server_id`, `version`, and `requires_auth`; it does not advertise endpoint URLs, and the endpoint list must never be exposed on an unauthenticated route. Read advertised URLs only from authenticated `GET /api/v1/server/endpoints`, which returns `{"server_id":"...","endpoints":[{"url":"...","kind":"external|bonjour|lan","label":"..."}]}`. Validate each URL and verify the paired `serverId` before sending any token.
- Refresh Bonjour candidates when the app becomes active, the network path changes, or a connection attempt fails. Merge only candidates whose `serverId` matches. Do not add periodic background polling as a substitute for guaranteed iOS execution.
- Coalesce concurrent `connect` calls for the same bookmark so only one connection attempt mutates app state, cancel the previous attempt when the target changes, and ignore results from superseded generations. Probe saved addresses concurrently. Give the explicitly selected address or, on a local network, the highest-ranked Bonjour or LAN address up to 500 ms from probe launch to succeed. If it fails or the window expires, use the first verified success. Without a preferred address, accept the first verified success immediately.
- User address changes in Settings must not require re-pairing. Adding, editing, selecting, or removing an address persists the bookmark and reconnects only when the active address changes.
- Treat HTTP 404 from authenticated `GET /api/v1/server/endpoints` as “no advertised endpoints,” not an error. Other failures fall back to Bonjour, manual, or the last known candidate; do not invent a local workaround.
- Compare the server's `capability_version` with the client floor (`capability_version` 3) and never with package semver. `ServerCapabilityCompatibility` owns that decision. When the server does not meet the client's requirements, record its `version` and `capability_version` through `ServerDiagnostics` so support can correlate the two; never log tokens or paired URLs.
- When `capability_version` is missing or below the client floor, `GET /api/v1/server/info` fails with `APIError.unsupportedServer`, and the app shows the server-update screen (`ServerUpdateRequiredView`) with a retry action instead of issuing unsupported API calls. Decode the lenient `ServerInfoCompatibilityProbe` before the strict `ServerInfo`; keep `ServerInfo.capabilityVersion` required, and treat a payload that does not identify a server as a decoding failure.

### 4.8 API Contract & Wire Compatibility

- `contracts/openapi.yaml` is the sole authority for endpoints, parameters, request and response shapes, enum wire values, date formats, and status codes. `contracts/CHANGELOG.md` identifies breaking changes. The implemented version is recorded in `contracts/implementation-status.md` (currently **v11.5.1**). The download operations in `contracts/openapi.yaml` — job creation (202 for a new job, 200 for a reused active one), polling, artifact download, acknowledge, and cancel — are the canonical download contract; the server repository's `DOWNLOAD_CLIENT.md` is a non-normative companion guide only.
- On every contract update: read the changelog, re-audit every operation and component schema into `contracts/gap-report.md`, implement all `PARTIAL`, `DIVERGENT`, and `MISSING` items, then update `implementation-status.md` with `IMPLEMENTED` rows and file:line references. Record unresolved spec defects in `contracts/deviations.md`; do not guess or silently work around them.
- Run `ruby scripts/contract_audit.rb` after any contract change and before merging or releasing; it fails when the contract version, audit coverage, or implemented status does not match `contracts/openapi.yaml`. Follow `contracts/AUDIT.md` for the manual audit steps the script cannot prove.
- Match JSON keys exactly. The spec uses snake_case keys; the client decodes with `.convertFromSnakeCase` and declares custom `CodingKeys` using the converted camel-case names (for example `sourceId`, `fileUrl`, `mediaId`). Verify the decoder strategy does not mangle any key.
- Preserve required versus optional versus nullable exactly. Decode unknown values only when the contract marks an enum or string open; closed enums fail decoding. Accept ISO-8601 timestamps with or without fractional seconds where the contract uses timestamps. Model error responses with the typed `APIError` envelope and preserve status semantics such as 401, 403, 404, 409, 410, 415, 416, 422, 429, and 503.
- Client DTOs intentionally mirror the complete contract schema, and client API wrappers intentionally cover every operation the contract marks as implemented. Fields that are decoded but not currently read by the UI or download logic, and wrappers with no current UI caller, are intentionally retained so the client surface stays aligned with the wire contract. Remove them only when the contract removes the field or operation, not as routine dead-code cleanup.
- Tests must assert the exact wire format with fixture JSON: field names, nullability, required-key omissions, enum raw values, timestamps, and error envelopes. Update fixtures in the same change as the model.
- Both projects are pre-1.0. Replace outdated shapes in place. Do not add compatibility shims, deprecated aliases, fallback keys, or dual-decoding paths.

## 5. Testing Requirements for Agents

1. Fast Headless Tests:
   - Run `swift test` from `Packages/LumaBadgerKit`. API client tests must use custom `URLProtocol` mocks to simulate server responses and errors (404, 403, 500) without real network calls.
   - Persistence tests must run in-memory via GRDB.
   - Conversion tests must cover capability gating, job decoding/error mapping, polling transitions, Range resume, size verification, acknowledgment, cancellation, and expired-job retry without real network calls.
   - Test playback resume calculation logic:
     - Under 30 seconds -> resume position = 0
     - 30s to 90% duration -> resume offered
     - 90%+ duration -> marked completed
   - Test HLS resume strategies A and B: immediate seek inside the advertised range, detached status polling cadence and progress, `completed` target clamping, 10-minute deadline, cancellation generations, 404 rebuild-once then expiry failure, server `failed` state, bounded transport retries, and `Retry-After` retention on `APIError.http`.
   - Contract conformance tests must use `contracts/openapi.yaml` as the source of truth and assert exact wire keys, required-key failures, nullable values, enum values, timestamps, and error envelopes. A spec change is not complete until its fixtures and `contracts/implementation-status.md` are updated.
2. iOS Compilation:
   - UIKit-only UI is excluded from macOS `swift test`; before completing UI or player features, build the app or compile the package for the iOS Simulator.
   - The Xcode scheme currently has no app/UI test target, so package tests are the automated test suite.
3. No Flaky Tests:
   - Avoid arbitrary Task.sleep delays in unit tests. Use structured expectations, async streams, or deterministic completion handlers.

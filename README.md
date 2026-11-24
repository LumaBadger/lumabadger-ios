# OpenVideo iOS Client (`openvideo-ios`)

A modern, native iOS and iPadOS client application written in Swift and SwiftUI for the OpenVideo ecosystem. Built to recreate the speed, simplicity, and direct file browsing of Air Video HD, with native support for multi-orientation video playback (portrait, landscape, square), background audio streaming, offline downloads, and developer support via StoreKit 2 tips.

---

## 1. Product Goals & User Experience

- **Frictionless Discovery:** Automatically discover OpenVideo servers running on the local Wi-Fi network via Bonjour (ZeroConf), with manual entry for remote HTTPS/port-forwarded connections.
- **File-Browser Paradigm:** Browse media files cleanly by folder hierarchy instead of waiting for heavy library scrapes or catalog synchronizations.
- **Universal Player:** Seamlessly play portrait (9:16 mobile videos), landscape (16:9 films/TV), square (1:1), and arbitrary aspect ratios with proper letterboxing/pillarboxing.
- **Native AVPlayer Controls:** Utilize Apple’s AVFoundation framework for butter-smooth scrubbing, AirPlay 2, Picture-in-Picture (PiP), and native WebVTT subtitle support.
- **Audio & Offline Support:** Stream music/audio files with background audio playback and Lock Screen controls; download converted or raw media for offline playback.
- **Zero Paywalls:** All streaming and utility features are 100% free and open source. Includes optional "Buy Me a Coffee" tips via StoreKit 2.

---

## 2. Technical Stack & Frameworks

| Domain | Technology / Framework | Justification |
|---|---|---|
| **Language & UI** | Swift 6 / SwiftUI | Declarative, modern, optimized for iOS 17+ and iPadOS |
| **Media Playback** | `AVFoundation` (`AVPlayer`, `AVPlayerLayer`) | Hardware decoding, low battery usage, AirPlay, PiP |
| **Networking** | `URLSession` + `async`/`await` | Native asynchronous REST operations and byte transfers |
| **Local Discovery** | `Network.framework` (`NWBrowser`) | Native, robust Bonjour/mDNS service discovery |
| **Offline Storage** | `AVAssetDownloadURLSession` + Filesystem | Background downloads resilient to app suspension |
| **Local State** | `SwiftData` or SQLite (`GRDB.swift`) | Offline downloads registry and cached server bookmarks |
| **Monetization** | `StoreKit 2` | Consumable tipping tokens ("Buy a Coffee", "Year of Coffee") |

---

## 3. Application Architecture

The app adopts an **MVVM + Service Layer** pattern:

```
+--------------------------------------------------------------------------+
| SwiftUI Views                                                            |
|  ├── ServerDiscoveryView (Bonjour list & manual HTTPS entry)             |
|  ├── FileBrowserView (Sources -> Subdirectories -> Media Items)          |
|  ├── VideoPlayerView (Custom AVPlayerLayer supporting 9:16 / 16:9)       |
|  ├── AudioPlayerView (Now Playing bar, artwork, lock screen controls)    |
|  ├── DownloadsView (Active background transfers, offline storage)        |
|  └── TipJarView (StoreKit 2 voluntary contribution sheet)                |
+--------------------------------------------------------------------------+
                                     |
                                     v
+--------------------------------------------------------------------------+
| View Models & Managers                                                   |
|  ├── ServerManager (Active server, pairing tokens, Bonjour listener)     |
|  ├── BrowserViewModel (Folder pagination, item listings, thumbnails)     |
|  ├── PlaybackSessionController (Direct vs HLS negotiation, heartbeat)    |
|  ├── DownloadManager (URLSession background tasks, pause/resume)         |
|  └── TipStore (StoreKit 2 product loader, transaction verification)      |
+--------------------------------------------------------------------------+
                                     |
                                     v
+--------------------------------------------------------------------------+
| Services & Infrastructure                                                |
|  ├── OpenVideoAPIClient (REST contracts, JSON decoding, auth headers)    |
|  ├── LocalCacheService (Thumbnail memory/disk cache)                     |
|  └── OfflineMediaStore (Manages downloaded files in Application Support) |
+--------------------------------------------------------------------------+
```

---

## 4. Player & Orientation Engine

Many modern home media libraries feature vertical (9:16) phone videos alongside horizontal (16:9) cinematic videos. The player dynamically conforms to the file's native aspect ratio:

1. **Aspect Ratio Detection:** Queries media metadata endpoint for `width`, `height`, and `rotation` tags prior to playback.
2. **Dynamic Video Gravity:**
   - `.resizeAspect` (Default): Full frame visible with non-destructive black bars.
   - `.resizeAspectFill`: Zoom to fill device viewport (user toggleable).
3. **Orientation Decoupling:** Browsing happens in whichever orientation the user holds their device. When playback initiates:
   - Landscape videos prompt full-width presentation or allow rotation.
   - Portrait videos display vertically without forcing unnecessary landscape orientation.
4. **Subtitles & Controls Overlay:** Subtitle rendering stays positioned inside the safe bounds of the visible frame regardless of aspect ratio.

---

## 5. Playback & State Management

- **Resume Rules:**
  - Watched < 30 seconds: Do not trigger resume prompt; start from beginning.
  - Watched 30s to 90%: Display resume prompt with saved timestamp.
  - Watched > 90%: Mark as completed.
- **Heartbeat:** Sends a progress update ping (`PUT /api/v1/history/{media_id}`) every 15 seconds, when paused, and upon view dismissal.
- **Playback Negotiation:**
  1. Client sends `POST /api/v1/playback/session`.
  2. Server responds with mode (`direct` or `hls`), playback URL, available WebVTT subtitle tracks, and resume timestamp.
  3. Client binds the URL directly to `AVPlayer`.

---

## 6. StoreKit 2 Voluntary Contributions

To support open-source development without restricting features:
- Products:
  - `openvideo.tip.coffee`: $9.99 (Consumable)
  - `openvideo.tip.annual`: $99.00 (Consumable annual support tip)
- Strict Rule: **No functional gating.** Every feature (streaming, downloading, transcoding, subtitles) is accessible without payment.

---

## 7. App Navigation Structure

```
TabView
├── Tab 1: "Browse" (NavigationStack)
│   ├── Server Selection (or auto-connect default)
│   ├── Source Directory List (Movies, Home Videos, Audio)
│   └── Folder / File Grid View (Async thumbnail cards, file type badges)
├── Tab 2: "History"
│   └── Recently watched videos with progress indicators and resume buttons
├── Tab 3: "Downloads"
│   └── Offline media manager (storage usage bar, play offline, delete)
└── Tab 4: "Settings"
    ├── Streaming quality preferences (Original, 1080p, 720p)
    ├── Remote connection configurations
    └── "Support OpenVideo" (Tip Jar)
```

---

## 8. MVP Implementation Roadmap

- [x] **Milestone 1: Project Setup, Networking & Server Management**
  - Scaffold SwiftUI Xcode project with iOS 17+ deployment target and Swift 6 mode.
  - Implement `OpenVideoAPIClient` supporting both HTTP (LAN/VPN) and HTTPS (remote) base URLs.
  - Implement local discovery listener via `NWBrowser` (`_openvideo._tcp.local`).
  - **Manual / Remote Server Entry:**
    - Build "Add Server Manually" sheet accepting custom Host/IP, Port, and Scheme (`http://` or `https://`).
    - Support Tailscale MagicDNS hostnames (e.g., `https://jesse-mac.tailscale.net:8080`), raw LAN/VPN IPs, and public DDNS domains.
    - Persist saved server bookmarks (name, base URL, device token) in local SQLite (`GRDB.swift`).
  - Implement 6-digit PIN pairing UI sheet connecting to `POST /api/v1/auth/pair` and store returned client token in iOS Keychain.

- [x] **Milestone 2: Navigation & Browsing UI**
  - Build Server Switcher / Connection Status header.
  - Source directory list and drill-down file browser views.
  - Lazy-loaded asynchronous image views for progressive thumbnail loading.

- [x] **Milestone 3: AVPlayer Video Engine & Multi-Orientation**
  - Integrate custom `VideoPlayerView` using `AVPlayerLayer` wrapped in SwiftUI.
  - Dynamic aspect ratio handling:
    - Portrait video (9:16) with vertical layout.
    - Landscape video (16:9) with rotation/widescreen layout.
    - Square and arbitrary aspect ratios with `.resizeAspect` letterboxing/pillarboxing.
  - Heartbeat progress tracking (`PUT /api/v1/history/{media_id}`) every 15 seconds, on pause, and on dismiss.
  - Resume playback prompt (under 30s = restart; 30s to 90% = prompt resume; >90% = completed).

- [x] **Milestone 4: Subtitles & Background Audio Player**
  - In-player audio track and WebVTT subtitle track selector.
  - Dedicated Audio Player view for music and audio files (MP3, M4A, FLAC, WAV).
  - Background audio mode with `AVAudioSession` category `.playback`.
  - Lock Screen and Control Center playback controls via `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter`.

- [x] **Milestone 5: Offline Downloads**
  - Background download manager using `URLSessionConfiguration.background(withIdentifier:)`.
  - Download state tracking (pending, downloading, paused, completed) stored in SQLite via GRDB.
  - Dedicated "Downloads" tab displaying local media library and storage usage bar.
  - Local offline video player bypassing server endpoints.

- [x] **Milestone 6: StoreKit 2 Voluntary Tips & Final Polish**
  - Voluntary tip jar sheet using StoreKit 2 (`openvideo.tip.coffee` and `openvideo.tip.annual`).
  - End-to-end verification over both local Bonjour and remote Tailscale/HTTPS connections.
  - App Store readiness, app icons, and accessibility labels.

- [x] **Milestone 7: Remaining Client Gaps & Hardening**
  - **P1 — User-visible**
    - Use `GET /api/v1/history` as a resume fallback when a playback response omits `resume_position_seconds`.
    - Build subtitle tracks from `MediaDetails.subtitleStreams` and `/api/v1/subtitles/{media_id}/{track_id}.vtt` when playback responses do not include them.
    - Refresh directory listings when returning to a folder or tab, and indicate that listings are cached client-side while the server scans live.
    - Show a clear unsupported-format message when playback returns 415 or audio cannot direct-play.
    - Invalidate cached thumbnails when a media item's `modified_at` changes.
    - Use `/api/v1/server/info` capabilities to hide or disable unsupported features.
    - Decode FastAPI `{"detail": "..."}` error responses so server messages reach the user instead of generic HTTP status errors.
    - Add image browsing UI (section/grid plus viewer) once the server exposes image entries.
  - **P2 — Resilience and polish**
    - Hide the quality picker or label it "Original" until server-side quality selection works.
    - Recover from stale media IDs after a server restart by re-browsing the containing directory and retrying once.
    - Restrict downloads to AVFoundation-playable media, or request a server-side compatible download, so completed offline files always open.
    - Explain in the Downloads UI that downloads are original files and offline playback depends on AVPlayer supporting the source container and codecs.
    - Persist `resumeData` for paused downloads and reconcile lingering `.downloading` records against active background tasks on launch.
    - Validate the saved token during connect and present a re-pair flow when an authenticated request returns 401.
    - Always end prepared playback sessions on view teardown, even when playback never started, to avoid orphaned HLS transcodes.
    - Parse Bonjour TXT records (`server_id`, `version`, `requires_auth`) and deduplicate saved bookmarks by server identity.

- [x] **Milestone 8: Audio Playback Coverage & Hardening**
  - Declare the remaining AVFoundation-native audio capabilities (ADTS AAC, CAF, and AIFF big-endian PCM) and verify direct/HLS playback for M4A/AAC, MP3, WAV/PCM, AIFF, and CAF. Keep FLAC and Opus server-transcoded per the codec strategy.
  - Handle `AVAudioSession` interruptions and route changes for background audio, such as phone calls, Siri, and headphone disconnects, reacting appropriately when playback can resume.

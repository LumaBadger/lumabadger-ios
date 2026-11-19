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

- [ ] **Milestone 1: Project Setup & Networking**
  - Scaffold SwiftUI Xcode project with iOS 17+ deployment target.
  - Implement `OpenVideoAPIClient` with async/await.
  - Implement Bonjour discovery service using `NWBrowser`.
- [ ] **Milestone 2: Navigation & Browsing UI**
  - Build Source folder list and drill-down file browser views.
  - Build lazy-loaded image views for progressive thumbnail loading.
- [ ] **Milestone 3: AVPlayer Video Engine**
  - Integrate custom `VideoPlayerView` using `AVPlayerLayer`.
  - Handle portrait (9:16), landscape (16:9), and square videos with `.resizeAspect`.
  - Implement 15-second progress heartbeat and resume prompt dialogs.
- [ ] **Milestone 4: Subtitles & Audio Player**
  - Support WebVTT subtitle track selection.
  - Add native audio playback with background audio and Lock Screen `MPNowPlayingInfoCenter` integration.
- [ ] **Milestone 5: Offline Downloads**
  - Background downloads via `URLSessionDownloadTask`.
  - Offline media browser and local player.
- [ ] **Milestone 6: StoreKit 2 & Polish**
  - Integrate Tip Jar sheet using StoreKit 2.
  - Final UI polish and remote connection testing.
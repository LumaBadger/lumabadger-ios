# OpenVideo iOS Client (`openvideo-ios`)

A modern, native iOS and iPadOS client application written in Swift and SwiftUI for the OpenVideo ecosystem. Built to recreate the speed, simplicity, and direct file browsing of Air Video HD, with native full-screen video and image viewing, background audio streaming, offline downloads, in-browser watch progress, and developer support via StoreKit 2 tips.

---

## 1. Product Goals & User Experience

- **Frictionless Discovery:** Automatically discover OpenVideo servers running on the local Wi-Fi network via Bonjour (ZeroConf), with manual entry for remote HTTPS/port-forwarded connections. Pair with a 6-digit PIN and an optional custom device name.
- **File-Browser Paradigm:** Browse media files cleanly by folder hierarchy instead of waiting for heavy library scrapes or catalog synchronizations.
- **Universal Player:** Seamlessly play portrait (9:16 mobile videos), landscape (16:9 films/TV), square (1:1), and arbitrary aspect ratios with proper letterboxing/pillarboxing.
- **Full-Screen Image Viewer:** Open images in a native full-screen cover with pinch-to-zoom, paging between images in the folder, and save-to-Photos.
- **Native AVPlayer Controls:** Utilize Apple’s AVFoundation framework for butter-smooth scrubbing, AirPlay 2, Picture-in-Picture (PiP), and native WebVTT subtitle support.
- **Audio & Offline Support:** Stream music/audio files with background audio playback and Lock Screen controls; download original media files for offline playback when AVFoundation supports their container and codecs.
- **Progress at a Glance:** Browse marks videos that have never been played and shows a thumbnail progress bar for partially watched videos, so a separate History tab is unnecessary.
- **Zero Paywalls:** All streaming and utility features are 100% free and open source. Includes optional "Buy Me a Coffee" tips via StoreKit 2.

---

## 2. Technical Stack & Frameworks

| Domain | Technology / Framework | Justification |
|---|---|---|
| **Language & UI** | Swift 6 / SwiftUI | Declarative, modern, optimized for iOS 17+ and iPadOS |
| **Media Playback** | `AVFoundation` (`AVPlayer`, `AVPlayerLayer`) | Hardware decoding, low battery usage, AirPlay, PiP |
| **Networking** | `URLSession` + `async`/`await` | Native asynchronous REST operations and byte transfers |
| **Local Discovery** | `Network.framework` (`NWBrowser`) | Native, robust Bonjour/mDNS service discovery |
| **Offline Storage** | `URLSessionConfiguration.background` + Application Support files | Background downloads resilient to app suspension |
| **Local State** | `GRDB.swift` (SQLite `DatabaseQueue`) | Saved servers, watch-progress cache, and offline registry |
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
|  ├── DownloadsTabView (Offline transfers, storage usage)                 |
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
|  ├── DownloadManager (Background URLSession, pause/resume)               |
|  └── TipStore (StoreKit 2 product loader, transaction verification)      |
+--------------------------------------------------------------------------+
                                     |
                                     v
+--------------------------------------------------------------------------+
| Services & Infrastructure                                                |
|  ├── OpenVideoAPIClient (REST contracts, JSON decoding, auth headers)    |
|  ├── ThumbnailCache / LocalCacheViewModel (Thumbnail + network cache)    |
|  └── OfflineMediaRepository / OfflineStorage (Application Support files) |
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
- **History & Progress:** There is no separate History tab. Browse reloads history after playback and on revision changes, marking videos with no history entry as "Unplayed" and drawing a thumbnail progress bar for partially watched videos. History can be cleared from Settings.

---

## 6. StoreKit 2 Voluntary Contributions

To support open-source development without restricting features:
- Products:
  - `openvideo.tip.coffee` (Consumable coffee tip)
  - `openvideo.tip.annual` (Consumable annual support tip)
- Prices are configured in App Store Connect and shown using StoreKit's localized `displayPrice`; the app does not hardcode dollar amounts.
- Strict Rule: **No functional gating.** Every feature (streaming, downloading, transcoding, subtitles) is accessible without payment.

---

## 7. App Navigation Structure

```
TabView
├── Tab 1: "Browse" (NavigationStack)
│   ├── Server Selection / pairing (or auto-connect default)
│   ├── Last visited folder restored on launch
│   ├── Source Directory List (Movies, Home Videos, Audio)
│   └── Folder / File Grid View (Async thumbnails, unplayed badges, progress bars)
├── Tab 2: "Downloads"
│   └── Offline media manager (storage usage bar, play offline, delete)
└── Tab 3: "Settings"
    ├── Streaming quality preferences (Original, 1080p, 720p)
    ├── Connection details, saved servers, and cache management
    ├── Clear watch history
    └── "Support OpenVideo" (Tip Jar)
```



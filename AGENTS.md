# AGENTS.md — Guidelines for AI Coding Agents (`openvideo-ios`)

This repository contains the native iOS and iPadOS client for **OpenVideo**, an open-source personal media streaming client built as a modern spiritual successor to Air Video HD. It connects to an OpenVideo Server instance (over local Bonjour discovery or remote HTTPS), browses media via a virtual file browser, streams multi-orientation video and audio via AVFoundation, downloads media for offline playback, and supports voluntary tips via StoreKit 2.

---

## 1. Core Architectural Tenets (Do Not Deviate)

1. **Thin `.xcodeproj` App Shell:** The Xcode project (`OpenVideo.xcodeproj`) must remain a thin host target responsible only for the main `@main` entry point, app delegate / scene lifecycle, app icon assets, signing, and top-level capabilities (Audio background mode, Network entitlements).
2. **Modular Domain Logic via Swift Packages:** Core domain logic (networking, media models, file browser state, playback orchestration, offline persistence) must live in modular Swift Package targets (e.g., local package `OpenVideoKit` or multi-package targets). Domain logic and tests must compile and test cleanly via Swift Package Manager commands without requiring a full simulator app build.
3. **Swift 6 Strict Concurrency:** The codebase enforces full Swift 6 language mode. All async boundaries must strictly adhere to data isolation rules:
   - UI layer and view models bound to `@MainActor`.
   - Models crossing actor boundaries must conform to `Sendable`.
   - Use structured concurrency (`async`/`await`, `TaskGroup`, `AsyncStream`); avoid unstructured `Task { }` unless attaching to a SwiftUI view lifecycle `.task`.
4. **Codec Strategy (Server Does the Heavy Lifting):** Do not pull in bulky third-party software decoders (like VLCKit, FFmpegKit, or MobileVLCKit) into the client. AVFoundation natively handles MP4, M4V, MOV, H.264, HEVC, AAC, MP3, ALAC, WAV, and WebVTT. Incompatible formats (MKV, AVI, WMV, FLAC, Opus) are transcoded or remuxed to HLS / MP4 on the fly by the OpenVideo server. The client should remain lightweight and rely on Apple frameworks.
5. **Zero Feature Gating:** StoreKit 2 tips are 100% voluntary. No streaming, downloading, transcoding, or audio playback features may be gated behind a tip.
6. **Fix Server Issues in the Server:** If a problem appears to be explicitly a server issue (for example, an incorrect `Content-Type`, status code, range response, transcoding output, or missing API field), do not mask it with a client workaround. Report the problem and the specific server change required instead. Implement client-side changes only for client defects or when the user explicitly asks for a client workaround.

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
# 1. Run unit tests on domain packages (Fast, headless, no simulator launch required)
swift test

# 2. Build the main iOS App scheme (Simulator)
xcodebuild build \
  -project OpenVideo.xcodeproj \
  -scheme OpenVideo \
  -destination 'platform=iOS Simulator,name=iPhone 16,OS=latest' \
  -derivedDataPath .build/DerivedData

# 3. Run all app and UI tests on simulator
xcodebuild test \
  -project OpenVideo.xcodeproj \
  -scheme OpenVideo \
  -destination 'platform=iOS Simulator,name=iPhone 16,OS=latest' \
  -derivedDataPath .build/DerivedData

3. Repository & Package Layout

openvideo-ios/
├── OpenVideo.xcodeproj          # Thin shell project (App target, Info.plist, Entitlements)
├── AGENTS.md                    # This instruction file
├── README.md                    # Architecture and product summary
├── OpenVideo/                   # App Shell Source
│   ├── App/
│   │   ├── OpenVideoApp.swift   # @main entry point; boots OpenVideoKit
│   │   └── RootTabView.swift    # 4-tab top-level navigation container
│   ├── Assets.xcassets          # App icons, accent colors
│   └── OpenVideo.entitlements   # Network access, background modes
└── Packages/
    └── OpenVideoKit/            # Core Local Swift Package containing domain modules
        ├── Package.swift
        ├── Sources/
        │   ├── OpenVideoCore/   # Pure domain models (Media, Source, PlaybackSession, Sendable types)
        │   ├── OpenVideoNetwork/# APIClient, Bonjour NWBrowser service, DTOs
        │   ├── OpenVideoStorage/# GRDB SQLite migrations, download registry, bookmarks
        │   ├── OpenVideoPlayer/ # AVPlayer controller, orientation engine, WebVTT coordinator
        │   └── OpenVideoUI/     # Reusable SwiftUI views (FileBrowser, CustomPlayer, TipJar)
        └── Tests/
            ├── OpenVideoCoreTests/
            ├── OpenVideoNetworkTests/ # Mock URLProtocol tests (offline API tests)
            ├── OpenVideoStorageTests/ # In-memory GRDB tests
            └── OpenVideoPlayerTests/  # Aspect ratio math, resume logic tests

4. Coding Standards & Conventions

4.1. Observation & SwiftUI

- Use the modern @Observable macro for view models instead of the legacy ObservableObject / @Published.
- Inject dependencies via standard initializer injection or SwiftUI .environment values.
- Never place network calls, database queries, or AVPlayer manipulations directly inside SwiftUI view bodies. Delegate all actions to @MainActor @Observable view models.

4.2. Media Player & Orientation Handling

The player must handle vertical video (9:16), horizontal video (16:9), and square video (1:1) gracefully:
- Wrap AVPlayerLayer via a SwiftUI UIViewRepresentable to dynamically set videoGravity:
  - .resizeAspect (Default): Shows the entire video without cropping.
  - .resizeAspectFill: Zooms to fill screen on user toggle.
- Do not lock the entire app interface orientation to landscape when playing a video. Let portrait videos play vertically and allow landscape videos to rotate or stretch to width.
- Subtitle overlays (WebVTT) must be pinned relative to the letterboxed video display rect, not floating outside the visible frame.

4.3. Background Audio & Now Playing

- When playing audio files (MP3, M4A, WAV, etc.), configure the AVAudioSession:

  try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
  try AVAudioSession.sharedInstance().setActive(true)

- Publish current track information to MPNowPlayingInfoCenter.default().nowPlayingInfo.
- Wire playback commands (play, pause, toggle, skip) to MPRemoteCommandCenter.shared().

4.4. Persistence with GRDB.swift

- Maintain a single shared DatabaseQueue or DatabasePool inside OpenVideoStorage.
- Always run database migrations using DatabaseMigrator:

  var migrator = DatabaseMigrator()
  migrator.registerMigration("v1_create_downloads") { db in
      try db.create(table: "offline_media") { t in
          t.column("id", .text).primaryKey()
          t.column("media_id", .text).notNull()
          t.column("title", .text).notNull()
          t.column("local_file_path", .text).notNull()
          t.column("file_size_bytes", .integer).notNull()
          t.column("downloaded_at", .datetime).notNull()
      }
  }

- Use parameterized queries or GRDB's query builder. In tests, initialize SQLite using in-memory databases (DatabaseQueue()).

4.5. Offline Downloads

- Use URLSessionConfiguration.background(withIdentifier: "org.openvideo.downloads").
- Save completed media files into the application’s Application Support/Downloads/ directory (not Caches/ or temporary folders that iOS can purge).
- Mark downloaded files with URLResourceValues.isExcludedFromBackupKey = true to respect Apple storage guidelines.

4.6. StoreKit 2 Guidelines

- Use the Product.products(for:) async API to fetch tip products:
  - openvideo.tip.coffee ($9.99 consumable)
  - openvideo.tip.annual ($99.00 consumable tip)
- Verify transactions via VerificationResult.verified(let transaction).
- Finish all transactions explicitly: await transaction.finish().
- Display a clear acknowledgment screen thanking the user without enabling extra features or paywalls.

5. Testing Requirements for Agents

1. Fast Headless Tests (swift test):
  - API client tests must use custom URLProtocol mocks to simulate server responses and errors (404, 403, 500) without real network calls.
  - Persistence tests must run in-memory via GRDB.
  - Test playback resume calculation logic:
    - Under 30 seconds -> resume position = 0
    - 30s to 90% duration -> resume offered
    - 90%+ duration -> marked completed
2. Simulator Test Verification:
  - Before completing UI or player features, verify using xcodebuild test on the iPhone 16 simulator destination.
3. No Flaky Tests:
  - Always avoid arbitrary Task.sleep delays in unit tests. Use structured expectations, async streams, or deterministic completion handlers.
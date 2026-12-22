# Changelog

## [Unreleased]

## [1.0.0-rc.1] - 2026-12-21

### New installation required

LumaBadger Player requires a fresh installation. Pair with
[LumaBadger Server](https://github.com/LumaBadger/lumabadger-server) using a new PIN.
The player leaves OpenVideo data untouched. Download media again in the new app.

### Added

- Read third-party licenses offline under Settings → About.
- Resume downloaded videos when connected to the server that supplied them.
  Disconnected playback does not sync progress later.

### Changed

- Downloads now belong to a server identity. Existing completed copies stay
  playable locally. Download again to associate them with a server and
  restart unfinished legacy transfers manually.
- Original downloads check container and codec support. If support is
  uncertain, the app requests conversion when available or asks before
  downloading an unverified original.
- Both optional tips are one-time consumable purchases.

### Fixed

- Preserve reverse proxy path prefixes when connecting and playing media.
- Load additional history pages for progress badges and resume.
- Check HTTP responses, byte ranges and file sizes before replacing a download.
  Recover interrupted conversions without restarting paused transfers.

[Unreleased]: https://github.com/LumaBadger/lumabadger-ios/compare/v1.0.0-rc.1...HEAD
[1.0.0-rc.1]: https://github.com/LumaBadger/lumabadger-ios/compare/v0.9.0...v1.0.0-rc.1

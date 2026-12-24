# LumaBadger iOS Release Roadmap

When migrating from OpenVideo, install LumaBadger Player separately and pair with
[LumaBadger Server](https://github.com/LumaBadger/lumabadger-server) using a new PIN.
RC1 users can keep their pairings and downloads.

This document tracks the work needed to ship the LumaBadger iOS client through TestFlight and the App Store. It is intentionally lightweight: trunk-based development, tag-driven releases, and a manual App Store submission boundary.

**Release priorities** — P0 blocks the candidate or its distribution. P1 must pass before public v1.0. P2 is deferred until after release. Start with the two download blockers in §1 while signing and CI work proceed in parallel.

**RC2 review, 2026-12-24** — All 246 Swift tests, the v11.5.1 contract
audit, version checks, Simulator build and unsigned Release device build
passed locally. Hosted checks, physical-device playback and signing remain open.

---

## Decisions

- **License:** Apache-2.0.
- **Branching:** Trunk-based development; short-lived feature branches; no permanent `develop` branch.
- **Default branch:** `master`.
- **Tagging:** Annotated SemVer tags (`v1.2.3`); the tag is the release source of truth.
- **Release boundary:** RC2 builds an unsigned app. TestFlight signing and upload are separate milestones. App Store submission remains manual.
- **Artifact rule:** Build once, test that build, and promote the same build to App Store review. Do not rebuild between TestFlight and submission.
- **Scope rule:** Avoid GitFlow, `fastlane match`, semantic-release, and a full UI-test matrix unless a concrete need appears.
- **Server compatibility rule:** Gate features on `capability_version` plus advertised capability flags, never on the server package version. See §1.
- **Server endpoint discovery:** Bonjour TXT is limited to `server_id`, `version`, and `requires_auth`; it never advertises endpoint URLs. After pairing, fetch the authenticated `GET /api/v1/server/endpoints` list and verify its `server_id` before sending the bearer token. The endpoint API is the sole source of advertised URLs.
- **API contract:** `contracts/openapi.yaml` (currently **v11.5.1**) is the sole authority for wire endpoints, shapes, enums, timestamps, and errors. Keep `contracts/gap-report.md` and `contracts/implementation-status.md` current, record ambiguities in `contracts/deviations.md`, and re-audit on every contract bump. No compatibility shims or dual-decoding paths.
- **Availability:** United States only for v1.0.
- **Desktop:** Offer the app on Apple Silicon Macs as “Designed for iPad.”
- **GitHub Release:** Not required for v1.0.
- **v1.0 media scope:** HLS and direct play only. Adaptive bitrate and MPEG-DASH are post-1.0 server work and must not be assumed by the client.

---

## 0. Remaining Release Inputs

Settled decisions are recorded in §1 (capability floor), §5 (tip products), §6 (demo server), and §7 (beta tags).

- [ ] Name the demo server owner/hostname and confirm the sample media and PIN rotation process.
- [ ] Confirm who creates the App Store Connect products. The Account Holder must accept the Paid Apps agreement; an Admin or App Manager can create the IAPs.
- [x] Use two voluntary consumables without recurring billing or feature gating.

---

## 1. P0 — Offline reliability and server compatibility

### Blocker 1 — Keep downloads attached to their owning server

- [x] Scope offline records, file paths, task identifiers, resume data and
      browser indicators by verified server identity and media ID. Preserve
      completed legacy files for local use only. Restart unfinished downloads
      manually from Browse. A rename retains the old association.
- [x] Route retries, polling, cancellation, acknowledgement and progress to
      the owning server. Pause server operations when it is unavailable.
      Reconnect through another verified address without duplicating downloads.
- [ ] Test two servers with identical source IDs and relative paths but
      different content. Switch during conversion, transfer and local playback,
      then relaunch. Verify the correct file opens and neither server receives
      the other's requests. Include a server rename and a revoked device.

### Blocker 2 — Verify downloads before marking them complete

- [x] Validate the HTTP response in the URLSession download completion
      delegate before moving a file. Check full versus resumed responses,
      range consistency, content and expected final size when known.
      Preserve any valid prior copy until replacement succeeds.
- [x] 235 Swift tests passed, including ownership, migration, byte ranges,
      truncation and delegate HTTP errors. The simulator package compiled.
- [ ] Exercise original and converted transfers with 200, valid 206, invalid
      ranges, 401, 403, 404, 410, 416, 503, truncated data and insufficient
      local disk space. Include HTTP errors delivered without transport errors.
      Never mark an error body playable or acknowledge a failed artifact.
      Confirm successful files play in airplane mode.

### P1 — Complete before public v1.0

- [x] Check container and codecs, prefer conversion when uncertain and require
      confirmation for unverified originals without conversion.
- [x] Page history, clarify device scope and resume downloads with their owner.
- [x] Reconcile transfers on reconnect and foreground, preserving paused jobs.
- [x] Verify 4K to 480p and 1080p to 720p server output and clarify quality settings.
- [x] Preserve advertised prefixes in manual entry and media requests.
- [ ] On devices verify badges beyond 200 entries, isolated clearing, resume,
      Wi-Fi changes, suspension, termination, server restart and job expiry.
      Test pairing through HLS, subtitles and downloads under a real proxy prefix.

### Contract baseline

The transport and identity checks are implemented, and the client tracks API contract **v11.5.1** (34 operations, 30 component schemas; v11.5.0 reports macOS privacy denials as `403` and adds the encoder stderr tail to `PlaybackSessionStatus.error`, and v11.4.0 gates the `download_jobs` and `download_quality_renditions` capabilities on conversion readiness). Diagnostics, explicit 404 classification, capability logging, the unsupported-server path, and the reused-download-job regression test are implemented; the compatibility matrix is published in `docs/compatibility-matrix.md`, with runtime verification tracked separately above.

### iOS handoff — server contract

Authenticated `GET /api/v1/server/endpoints` requires the device bearer token and returns:

```json
{"server_id":"...","endpoints":[{"url":"https://...","kind":"external","label":"..."}]}
```

`kind` is one of `external`, `bonjour`, or `lan`. Bonjour TXT is fixed to `server_id`, `version`, and `requires_auth`; it does not advertise endpoint URLs, and the server must not expose the endpoint list on an unauthenticated route.

#### Client contract status

The contract audit is enforced: `contracts/AUDIT.md` defines the procedure, `scripts/contract_audit.rb` checks version agreement, audit coverage, implemented status, and the change-coupled rule (a spec change must land with a refreshed `gap-report.md` and `implementation-status.md`), and `.github/workflows/contract-audit.yml` runs the gate on pull requests, pushes to `master`, and release tags.

- [x] Include the implemented contract version in the published client/server compatibility matrix. The matrix lives in `docs/compatibility-matrix.md` and records the implemented contract version (v11.5.1), every supported endpoint (all 34 contract operations), the client capability floor (`capability_version` 3, implemented version 6), and the graceful-degradation behavior for each capability level.

#### Server confirmations — closed 2026-12-15

`contracts/openapi.yaml` already answers the following, so they need no server round-trip:

- `capability_version` is a required integer on `ServerInfo`; the contract has no `compatibility_floor` field. The support floor is the client-side decision `capability_version` 3.
- `ServerInfo` requires `server_id`, `version`, `capability_version`, `capabilities`, and `audio_capabilities`.
- `ServerEndpoints` requires `server_id` and `endpoints`; endpoint `kind` values are fixed by the contract to `external`, `bonjour`, and `lan`.
- Contract v11.3.0 requires `server_id` on `PinResponse` and `PairedDeviceResponse`.

Confirmed with the server (2026-12-15):

- `server_id` is present on both pairing responses (`PinResponse` and `PairedDeviceResponse`).
- `server_id` is stable and consistent across `/api/v1/server/info`, `/api/v1/server/endpoints`, Bonjour TXT, and pairing responses.
- The server still advertises `download_jobs` unconditionally. The contract documents `429`, `503 FFMPEG_UNAVAILABLE|DISK_LOW`, `415`, and `422` on the download create and poll operations as expected responses, and the client already handles them.
- The server repository points every download reference at `contracts/openapi.yaml` (commit `bf34353`); `DOWNLOAD_CLIENT.md` is a non-normative companion guide. The OpenAPI download operation and its 202/200, polling, artifact, acknowledge, and cancel contracts are canonical.

#### Completed client checks

- [x] Treat HTTP 404 explicitly as “no advertised endpoints” rather than silently ignoring every failure; log non-404 failures at debug level. `AppEnvironment.mergingAdvertisedEndpoints` classifies 404 as “no advertised endpoints” and logs every other failure at debug level through `ServerDiagnostics`.
- [x] Add regression tests for: 404 fallback, malformed/duplicate URLs, and candidate ordering. `AdvertisedEndpointLookup` and `AdvertisedEndpointMerger` are covered by `AdvertisedEndpointTests`; endpoint decode/kind mapping and pairing mismatch rejection already have coverage.
- [x] Keep Bonjour TXT parsing limited to its three fixed keys; add a test proving endpoint URLs are never accepted from an unauthenticated TXT record. `BonjourTXTRecord` reads only `server_id`, `version`, and `requires_auth`, and `BonjourTXTRecordTests` proves that endpoint URLs carried in a TXT record are ignored.
- [x] Log the server’s `version` and `capability_version` on a capability mismatch for support. Do not compare package semver. `ServerCapabilityCompatibility` compares `capability_version` against the client floor (3) and the implemented capability version (6), and `ServerDiagnostics` records the server `version` and `capability_version` whenever the client stores server info.
- [x] Add focused capability tests for versions 2, 3, and 4 (with and without `download_jobs`); v5/v6 combinations are already covered. `ServerCapabilityVersionTests` covers the support floor, direct downloads without conversion, and the version-4 conversion gate.
- [x] Add the unsupported-server path for missing or `< 3` `capability_version` without crashing, and verify it in the release QA matrix. `serverInfo()` decodes a lenient compatibility probe first and throws `APIError.unsupportedServer` when `capability_version` is missing or below the client floor; pairing and connect both surface the server-update screen (`ServerUpdateRequiredView`) with a retry action instead of crashing or issuing unsupported API calls. `UnsupportedServerTests` and `UnsupportedServerConnectionTests` cover the network and UI paths, and §8 lists the manual check.
- [x] Add an API-level regression test for the 200 reused-active-job create response; 202 is already covered. `DownloadJobTests.testCreateJobDecodesReusedActiveJobFromStatus200` posts to `/api/v1/downloads`, asserts the request body, and checks that the `200` response body decodes into the reused job with its status, progress, size, and expiry.

### Capability negotiation

**v1.0 floor: `capability_version` 3.**

| Server capability | Client behavior |
|---|---|
| `>= 4` and `download_jobs` | Conversion available. Check `download_quality_renditions` separately |
| `>= 4` without `download_jobs` | Hide conversion and rendition controls |
| `3` | Browse, direct/HLS playback, subtitles, images, and direct downloads; conversion hidden; non-blocking update notice |
| missing or `< 3` | Unsupported: show a server-update screen; do not attempt unsupported API calls |

### Convert-and-download

- [x] Update the compatibility matrix with RC2 contract and local test results.
- [ ] Verify on devices that explicit download quality requires job support and the rendition flag, including loss and recovery of readiness.

---

## 2. P0 — CI and Release Gate

[Release setup](docs/release.md) covers hosted settings, versioning and signing.
Local unsigned simulator and device builds passed with Xcode 27.3. Record
local verification alongside Ubuntu CI results.

- [x] Add `.github/workflows/ci.yml`.
- [x] Move Apple builds to local verification and hosted workflows to Ubuntu.
- [x] Run `swift test --disable-automatic-resolution` in `Packages/LumaBadgerKit`.
- [x] Build for `generic/platform=iOS Simulator` with `CODE_SIGNING_ALLOWED=NO`.
- [x] Cancel superseded runs with workflow `concurrency`.
- [x] Pin workflow actions, add workflow lint and configure weekly Dependabot
      checks for Swift and GitHub Actions. Review issue forms and RC notes.
- [ ] Confirm hosted dependency updates and private vulnerability reporting.
- [ ] Verify a clean checkout passes without local state.
- [ ] Protect the default branch, require pull requests and passing CI.
- [ ] Protect `v*` tags from deletion or moving.
- [x] Document the short-lived branch convention (`feat/*`, `fix/*`, `chore/*`).
- [x] Require annotated SemVer tags created from the default branch.
- [x] Document the hotfix path: branch from the release tag, fix, tag a patch release (no `release/x.y` branch for v1.0).
- [x] Add a pull request template with a release-impact checklist.

---

## 3. P0 — Versioning

Build settings already exist (`MARKETING_VERSION` `1.0.0`, `CURRENT_PROJECT_VERSION` `1000`). Tag builds override both values. Keep local defaults unchanged.

- [x] Derive `CFBundleShortVersionString` from the tag, stripping the leading `v`.
- [x] Derive `CFBundleVersion` from a monotonic CI counter with a documented offset, using `github.run_number + 1000`.
- [x] Document that the build counter must never reset.
- [x] Stop committing manual version bumps.
- [ ] Verify App Store Connect accepts the generated marketing version and build number.

```bash
VERSION="${GITHUB_REF_NAME#v}"
BUILD=$((GITHUB_RUN_NUMBER + 1000))

xcodebuild archive \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD" \
  ...
```

---

## 4. P0 — Privacy and Compliance

- [x] Add `PrivacyInfo.xcprivacy` with collected-data and required-reason API declarations.
- [x] Audit for required-reason APIs such as `UserDefaults`, file timestamps, and disk-space checks.
- [x] Set `ITSAppUsesNonExemptEncryption` to `NO` if only standard HTTPS is used.
- [x] Audit third-party dependencies (for example GRDB) for privacy manifests.
- [ ] Verify public access to the [privacy policy](https://lumabadger.org/privacy/) and [support page](https://lumabadger.org/support/).
- [ ] Complete App Store privacy nutrition labels.

---

## 5. P0 — App Store Connect and Signing

### Account and signing

- [ ] Enroll in the Apple Developer Program.
- [ ] Complete paid apps agreements, tax, and banking setup.
- [ ] Create the App Store Connect app record with bundle ID `org.lumabadger.player` and an SKU.
- [ ] Create an App Store distribution certificate and provisioning profile.
- [ ] Create an App Store Connect API key for CI uploads.
- [ ] Store signing secrets in a protected `production` GitHub Environment.
- [ ] Document certificate, profile, and API-key renewal/rotation.

### Products and metadata

- [ ] Create the Buy a Coffee consumable `lumabadger.tip.coffee` at $9.99.
- [ ] Create the one-time consumable `lumabadger.tip.annual` at $99. It must not auto-renew and must never unlock functionality.
- [ ] Add localized one-time tip descriptions and review screenshots.
- [x] Restrict TipStore to consumables and provide `LumaBadger.storekit`.
- [ ] Confirm the products are created by the intended App Store Connect owner before uploading the first build.
- [x] Prepare iPhone and iPad marketing screenshots.
- [ ] Verify both sets in the intended App Store Connect display slots.
- [ ] Write the description, keywords, category, age rating, copyright, support URL, and privacy policy URL.
- [ ] Set App Store availability to the United States only for v1.0.
- [ ] Enable “Designed for iPad” availability on Apple Silicon Macs in App Store Connect.

---

## 6. P0 — App Review Readiness

- [ ] Stand up a public HTTPS demo server with a read-only, public-domain sample library (MP4/HLS, image, audio). Put the manual URL and pairing PIN in the App Review notes; do not rely on Bonjour for review.
- [ ] Keep the demo stable through review: owned hostname and certificate, seeded media, rate limiting, no destructive endpoints, and a documented PIN rotation after review.
- [ ] Verify the review path end to end: enter URL manually, pair, browse, direct play, HLS, image, and direct download. Exercise conversion only if `download_jobs` is enabled.
- [x] Write review notes explaining that the app is a client for a user-hosted server and that no account is created in-app.
- [ ] Record a short walkthrough video as a review fallback.
- [x] Create a release checklist covering signing, version, privacy, screenshots, IAP, review notes, TestFlight, and phased release.
- [x] Create a hotfix and rollback playbook, including the documented no-rollback reality of App Store releases.

---

## 7. P1 — TestFlight Release Workflow

Tags validate release identity. Local verification builds unsigned binaries. Signing, uploads and promotion
remain separate external release work. The table describes the intended distribution.

| Git tag | TestFlight destination | App Store submission |
|---|---|---|
| `v1.0.0-beta.N` | Internal group only | No |
| `v1.0.0-rc.N` | Internal plus external TestFlight, optional Beta App Review | No |
| `v1.0.0` | Verify the uploaded build, then submit that same build | Yes |

- [x] Add `.github/workflows/release.yml` triggered by `v*` tags.
- [ ] Put the release job behind the protected `production` environment.
- [x] Derive the TestFlight channel from the tag suffix; do not expose prerelease tags to the App Store listing.
- [x] Strip the SemVer prerelease suffix from `CFBundleShortVersionString`; keep a single monotonic `CFBundleVersion` counter using `github.run_number + 1000`.
- [ ] Import the distribution certificate and provisioning profile from secrets.
- [ ] Archive and export with `method=app-store-connect`.
- [ ] Upload the build to TestFlight using the App Store Connect API key.
- [ ] Fail closed when signing or upload credentials are missing.
- [ ] Promote the same tested build to App Store review; do not rebuild.

---

## 8. P1 — Release QA

- [ ] Run internal TestFlight testing on a physical iPhone and iPad with the
      packaged Apple Silicon server. Record OS versions, build IDs, media
      fixtures, failures and retest results before submission.
- [ ] Run the §1 regressions on the candidate. Verify authenticated Direct
      Play, HLS playlists and segments, seeking, AirPlay, PiP and background
      audio over LAN and remote HTTPS. Test network loss and server restart.
- [ ] Exercise MP4, MKV, AVI/WMV, HEVC, incompatible audio, FLAC/Opus,
      embedded and sidecar subtitles, long videos and corrupt files.
      Confirm actionable errors and recovery without restarting the app.
- [ ] Verify the functional matrix:
  - [ ] Switch servers from the Browse root and a nested folder. Try rapid
        selections, an unreachable server and Done during connection. Confirm
        the switcher stays dismissed and the correct folder trail is restored.
  - [ ] Switch Wi-Fi to cellular during a connection and foreground the app
        while changing servers. Verify a late refresh cannot restore the old server.
  - [ ] Bonjour discovery, pairing, manual host/port, reconnect after network change.
  - [ ] Direct play and HLS video, portrait/landscape/square, subtitles, and audio-only playback.
  - [ ] Background audio, Lock Screen controls, interruptions, headphone disconnect.
  - [ ] AirPlay, Picture-in-Picture, full-screen rotation and dismissal.
  - [ ] Image browsing, zoom, paging, save-to-Photos permission.
  - [ ] Direct download, converted download, pause/resume, Wi-Fi-only, expired-job retry, offline playback.
  - [ ] Test both one-time tips in the sandbox, including cancellation and repeat purchases.
  - [ ] Capability matrix: `capability_version` 4 with and without `download_jobs`, version 3 core-only, and missing/`< 3` shows the update screen.
  - [ ] Unsupported-server path: pair and connect against a server reporting `capability_version` 2, or omitting it; the update screen appears, no playback or download calls are made, and "Try Again" recovers after the server is updated.
  - [ ] Endpoint API identity check: matching `server_id`, mismatched `server_id`, 404 fallback, and malformed endpoint entries.
- [ ] Verify VoiceOver, Dynamic Type, dark mode, and all supported orientations.
- [ ] Run external TestFlight testing and Beta App Review if needed.
- [ ] Submit the tested build to App Store review.
- [ ] Enable phased release after approval.

---

## 9. First Release Sequence

Merge the RC preparation PR into `master` and follow the [RC2 handoff](docs/release.md#rc2-handoff).
The remaining steps cover distribution and the stable release.

1. Resolve the remaining §0 inputs: demo server owner/credentials and App Store Connect product creator.
2. Close the §1 server-compatibility gaps and land the regression tests.
3. Verify hosted CI from a clean checkout and require all three PR checks.
4. Verify the bundled privacy manifest and encryption declaration. Publish privacy and support URLs.
5. Create the App Store Connect record, IAPs, signing assets, and CI secrets.
6. Prepare the demo server, screenshots, metadata, and review notes.
7. Enable and verify signing and upload before tagging `v1.0.0`.
8. Upload to TestFlight and run the §8 functional matrix.
9. Submit the tested build to App Store review.
10. Release with phased rollout.

---

## 10. Definition of Done for v1.0

- [ ] Both download blockers and all §1 P1 scenarios pass on the tested release pair.

- [ ] Re-audit the release candidate against the latest `contracts/openapi.yaml` before tagging `v1.0.0`.
- [ ] Server compatibility has explicit logging, 404 handling, and regression tests.
- [ ] The default branch is protected and required CI passes on a clean checkout.
- [ ] Tag `v1.0.0` archives and uploads to TestFlight without manual local steps.
- [ ] Privacy manifest, privacy policy, support page, and nutrition labels are ready.
- [ ] App Store Connect record, IAPs, signing assets, and metadata are ready.
- [ ] A demo server and review notes are available for App Review.
- [ ] The release QA matrix passes on the tested build.
- [ ] The tested build is submitted to and approved by App Store review.
- [ ] The release is live with phased rollout.

---

## 11. P2 — After v1.0

### v1.1.0 — Browse grid view and watched status

- [ ] Add a List/Grid selector to the Browse toolbar. Default to List and
      remember the selected layout across launches.
- [ ] Adapt the grid to iPhone and iPad widths, including Split View. Keep the
      existing media sections, playback progress, unplayed indicators and
      download actions available in both layouts.
- [ ] Swipe right on an unplayed or in-progress video to mark it as Watched,
      or on a watched video to mark it as Unwatched. Keep swipe left for
      downloads. Offer the same actions in List and Grid context menus.
- [ ] Coordinate explicit watched status updates with the server. Marking a
      video as Watched clears its resume position. Marking it as Unwatched
      restores the Unplayed indicator. Verify both changes survive relaunch
      without sending fabricated playback progress.

### Release automation

Not v1.0 blockers; do not delay TestFlight for these.

- [ ] Optionally create a GitHub Release from the same tag after the App Store build; it is not a v1.0 requirement.
- [ ] Mark beta tags as GitHub prereleases if GitHub Releases are adopted.
- [ ] Attach dSYM archives and checksums.
- [ ] Link to TestFlight and the App Store listing.
- [ ] Add one XCUITest smoke test target and run it on a single simulator.
- [ ] Cache SwiftPM dependencies and build output; review macOS minutes and caching costs.
- [ ] Establish a crash and feedback loop through App Store Connect and TestFlight; optionally add MetricKit.
- [ ] Decide the release cadence.

---

### Product improvements to consider

- [ ] Coordinate persistent identity migration, cross-device profiles and disconnected progress reconciliation with the server.
- [ ] Consider Continue Watching, playback information, connection type, download size estimates, additional track selection and converted-file subtitles.
- [ ] Revisit controller decomposition after the lifecycle tests are in place.
- [ ] Defer new platforms, library aggregation, catalog indexing and additional decoder frameworks.

### Other deferred work

- `fastlane match` or other signing services.
- Semantic-release or conventional-commit-driven version calculation.
- GitFlow or long-lived `/release/x.y` branches.
- A full simulator/device UI-test matrix.
- Fully automated App Store submission and release.
- macOS notarization, which is not required for App Store distribution.
- Adaptive bitrate and MPEG-DASH. Both are post-1.0 server work.

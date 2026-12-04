# OpenVideo iOS Release Roadmap

This document tracks the work needed to ship the OpenVideo iOS client through TestFlight and the App Store. It is intentionally lightweight: trunk-based development, tag-driven releases, and a manual App Store submission boundary.

**Legend:** `[ ]` open · `[x]` done and verified · `[!]` decision needed

**Last audited:** 2026-12-04 at `775268d` · API contract **v11.0.2** · `swift test --disable-sandbox` in `Packages/OpenVideoKit`: 111 tests passing.

**Current reality check:** the product surface is substantially built (browsing, playback, subtitles, PiP/AirPlay, background audio, images, direct downloads, server conversion, saved endpoints, StoreKit tips). The remaining v1.0 work is release engineering, App Store readiness, and a small server-compatibility closeout — not new player features.

---

## Decisions

- **License:** Apache-2.0.
- **Branching:** Trunk-based development; short-lived feature branches; no permanent `develop` branch.
- **Default branch:** `master`.
- **Tagging:** Annotated SemVer tags (`v1.2.3`); the tag is the release source of truth.
- **Release boundary:** CI archives and uploads to TestFlight; App Store submission and release remain manual.
- **Artifact rule:** Build once, test that build, and promote the same build to App Store review. Do not rebuild between TestFlight and submission.
- **Scope rule:** Avoid GitFlow, `fastlane match`, semantic-release, and a full UI-test matrix unless a concrete need appears.
- **Server compatibility rule:** Gate features on `capability_version` plus advertised capability flags, never on the server package version. See §1.
- **Server endpoint discovery:** Bonjour TXT is limited to `server_id`, `version`, and `requires_auth`; it never advertises endpoint URLs. After pairing, fetch the authenticated `GET /api/v1/server/endpoints` list and verify its `server_id` before sending the bearer token. The endpoint API is the sole source of advertised URLs.
- **API contract:** `contracts/openapi.yaml` (currently **v11.0.2**) is the sole authority for wire endpoints, shapes, enums, timestamps, and errors. Keep `contracts/gap-report.md` and `contracts/implementation-status.md` current, record ambiguities in `contracts/deviations.md`, and re-audit on every contract bump. No compatibility shims or dual-decoding paths.
- **Availability:** United States only for v1.0.
- **Desktop:** Offer the app on Apple Silicon Macs as “Designed for iPad.”
- **GitHub Release:** Not required for v1.0.
- **v1.0 media scope:** HLS and direct play only. Adaptive bitrate and MPEG-DASH are post-1.0 server work and must not be assumed by the client.

---

## 0. Decisions and Remaining Release Inputs

Settled for v1.0:

- `[x]` **Capability floor:** support `capability_version` **3 and newer**. Version 4 with `download_jobs` enables conversion; version 4 without the flag enables everything except conversion. Missing or `< 3` shows an unsupported-server update screen. Never gate on the package version. Full matrix in §1.
- `[x]` **Demo server approach:** public HTTPS server with seeded read-only sample media and a manual URL + pairing PIN in the App Review notes. No bundled demo mode and no Bonjour-only demo.
- `[x]` **Tip products:** `openvideo.tip.coffee` is a $9.99/month auto-renewable subscription; `openvideo.tip.annual` is a $99 one-time consumable. Both are voluntary, unlock nothing, and fund app/server development.
- `[x]` **Beta tags:** `v1.0.0-beta.N` goes to internal TestFlight only; `v1.0.0-rc.N` goes to internal plus external TestFlight/Beta review; `v1.0.0` is uploaded to TestFlight, verified, then manually submitted to App Store review. See §7.

Remaining inputs (resolve before submission; they do not block client implementation):

- `[ ]` Name the demo server owner/hostname and confirm the sample media and PIN rotation process.
- `[ ]` Confirm who creates the App Store Connect products. The Account Holder must accept the Paid Apps agreement; an Admin or App Manager can create the IAPs.
- `[ ]` Validate that App Review accepts a voluntary auto-renewable subscription that unlocks no functionality. If rejected, fall back to a one-time coffee consumable without changing the $99 annual product.

---

## 1. P0 — Server Compatibility Closeout

The transport and identity checks are implemented, and the client now tracks API contract **v11.0.2** (33 operations, 29 component schemas). The remaining closeout gaps are diagnostics, explicit 404 classification, and regression coverage.

### iOS handoff — server contract

Authenticated `GET /api/v1/server/endpoints` requires the device bearer token and returns:

```json
{"server_id":"...","endpoints":[{"url":"https://...","kind":"external","label":"..."}]}
```

`kind` is one of `external`, `bonjour`, or `lan`. Bonjour TXT is fixed to `server_id`, `version`, and `requires_auth`; it does not advertise endpoint URLs, and the server must not expose the endpoint list on an unauthenticated route.

#### Client contract status

- `[x]` Audit and implement API contract v11.0.2; `contracts/gap-report.md` covers every operation and schema and `contracts/implementation-status.md` records file:line status.
- `[x]` Keep the wire models and fixtures aligned with the contract, including required non-null browse `limit`.
- `[ ]` Re-run the contract audit on every `contracts/openapi.yaml` change before merging or releasing.
- `[ ]` Include the implemented contract version in the published client/server compatibility matrix.

#### Server-agent confirmations

- `[ ]` Do not add a `compatibility_floor` field. The floor is a client-side support decision (`capability_version` 3); the server reports its own integer `capability_version` (currently 4) and preserves the v3 contract.
- `[ ]` Public `/api/v1/server/info` returns `server_id` (uuid5 of server name + hostname, stable across restarts, no legacy `id`) and agrees with `/api/v1/server/endpoints` and Bonjour TXT. Pairing responses (`PinResponse`, `PairedDeviceResponse`, `DeviceInfo`) do **not** carry `server_id`; the client must read it from `/info`. Renaming the server or hostname changes `server_id`.
- `[ ]` Authenticated `/api/v1/server/endpoints` returns the exact shape above with a matching `server_id`, absolute URLs, and `kind` in `external|bonjour|lan`. The route is always registered; a 404 only means an older server lacks the route, not that the current server has no endpoints.
- `[ ]` Fix `download_jobs` advertising: the server currently lists it unconditionally (`routes_server.py:113`) without probing ffmpeg/disk in `/info`. Gate it on operational conversion, or document that clients must treat `429`, `503 FFMPEG_UNAVAILABLE|DISK_LOW`, `415`, and `422` as expected create/poll responses.
- `[ ]` Point any remaining `DOWNLOAD_CLIENT.md` references in the server repository and handoff at `contracts/openapi.yaml`; the OpenAPI download operation and its 202/200, polling, artifact, acknowledge, and cancel contracts are canonical.

- `[x]` Call authenticated `GET /api/v1/server/endpoints` after pairing and on reconnect.
- `[x]` Persist returned candidates and try them in priority order.
- `[x]` Probe unauthenticated `serverInfo()` and compare `serverId` before sending the paired bearer token.
- `[x]` Guarantee a paired bookmark persists `server_id`: backfill it from `/api/v1/server/info` when `PairResponse.serverId` is absent, then reconcile it with `/api/v1/server/endpoints`.
- `[x]` Legacy bookmarks without `server_id`: probe the saved manual endpoint first, adopt and persist its `server_id`, and do not send the bearer token to advertised candidates while identity is still unknown; if the manual probe fails, surface the connection failure so the user can re-pair.
- `[x]` Fall back to the manually entered host/port.
- `[ ]` Treat HTTP 404 explicitly as “no advertised endpoints” rather than silently ignoring every failure; log non-404 failures at debug level.
- `[ ]` Add regression tests for: endpoint decode, 404 fallback, `serverId` mismatch rejection, malformed/duplicate URLs, and candidate ordering.
- `[ ]` Keep Bonjour TXT parsing limited to its three fixed keys; add a test proving endpoint URLs are never accepted from an unauthenticated TXT record.
- `[x]` Handle documented conversion failures: `415` unsupported media, `422` probe/profile failure, `429` queue/device limit, `503 FFMPEG_UNAVAILABLE|DISK_LOW`, and `410 EXPIRED`; expose retry rather than polling forever.

### Capability negotiation

**v1.0 floor: `capability_version` 3.**

| Server capability | Client behavior |
|---|---|
| `>= 4` and `download_jobs` | Full feature set, including conversion |
| `>= 4` without `download_jobs` | Full feature set except conversion |
| `3` | Browse, direct/HLS playback, subtitles, images, and direct downloads; conversion hidden; non-blocking update notice |
| missing or `< 3` | Unsupported: show a server-update screen; do not attempt unsupported API calls |

- `[x]` Read `version` and `capability_version` from `GET /api/v1/server/info` after pairing.
- `[x]` Hide convert-and-download (`download_jobs`) when `capability_version < 4`.
- `[x]` Require both `capability_version >= 4` and the `download_jobs` capability.
- `[ ]` Log the server’s `version` and `capability_version` on a capability mismatch for support. Do not compare package semver.
- `[ ]` Add focused tests for: version < 4, version >= 4 without `download_jobs`, and version >= 4 with `download_jobs`.
- `[ ]` Add the unsupported-server path for missing or `< 3` without crashing, and verify it in the release QA matrix.

### Convert-and-download

- `[x]` `POST /api/v1/downloads` handles 202 (new job) and 200 (reused active job).
- `[x]` Poll job JSON; do not hold the create request open.
- `[x]` Cover ready, queued, converting, expired, rate-limit, and resume paths in storage tests.
- `[ ]` Add API-level regression tests for both 202 and 200 create responses.
- `[ ]` Publish the client/server compatibility matrix: implemented API contract version, supported endpoints, capability floor, and graceful degradation.

---

## 2. P0 — CI and Release Gate

- `[ ]` Add `.github/workflows/ci.yml`.
- `[ ]` Pin the macOS runner image and Xcode version.
- `[ ]` Run `swift test --disable-sandbox` in `Packages/OpenVideoKit`.
- `[ ]` Build for `generic/platform=iOS Simulator` with `CODE_SIGNING_ALLOWED=NO`.
- `[ ]` Cancel superseded runs with workflow `concurrency`.
- `[ ]` Verify a clean checkout passes without local state.
- `[ ]` Protect the default branch, require pull requests and passing CI.
- `[ ]` Protect `v*` tags from deletion or moving.
- `[ ]` Document the short-lived branch convention (`feat/*`, `fix/*`, `chore/*`).
- `[ ]` Require annotated SemVer tags created from the default branch.
- `[ ]` Document the hotfix path: branch from the release tag, fix, tag a patch release (no `release/x.y` branch for v1.0).
- `[ ]` Add a pull request template with a release-impact checklist.

---

## 3. P0 — Versioning

- `[x]` `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` are build settings (currently `0.1.0` / `1`).
- `[ ]` Derive `CFBundleShortVersionString` from the tag, stripping the leading `v`.
- `[ ]` Derive `CFBundleVersion` from a monotonic CI counter with a documented offset, such as `github.run_number + 1000`.
- `[ ]` Document that the build counter must never reset.
- `[x]` Define beta tag behavior and its TestFlight mapping (see §7).
- `[ ]` Stop committing manual version bumps.
- `[ ]` Verify App Store Connect accepts the generated marketing version and build number.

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

- `[ ]` Add `PrivacyInfo.xcprivacy` with collected-data and required-reason API declarations.
- `[ ]` Audit for required-reason APIs such as `UserDefaults`, file timestamps, and disk-space checks.
- `[ ]` Set `ITSAppUsesNonExemptEncryption` to `NO` if only standard HTTPS is used.
- `[x]` Local network and Bonjour usage descriptions are present in `Info.plist`.
- `[ ]` Audit third-party dependencies (for example GRDB) for privacy manifests.
- `[ ]` Publish a privacy policy and support page.
- `[ ]` Complete App Store privacy nutrition labels.

---

## 5. P0 — App Store Connect and Signing

### Account and signing

- `[ ]` Enroll in the Apple Developer Program.
- `[ ]` Complete paid apps agreements, tax, and banking setup.
- `[ ]` Create the App Store Connect app record with bundle ID `org.openvideo.ios` and an SKU.
- `[ ]` Create the App Store distribution certificate and provisioning profile.
- `[ ]` Create an App Store Connect API key for CI uploads.
- `[ ]` Store signing secrets in a protected `production` GitHub Environment.
- `[ ]` Document certificate, profile, and API-key renewal/rotation.

### Products and metadata

- `[ ]` Create subscription group “OpenVideo Support” and the auto-renewable monthly product `openvideo.tip.coffee` at $9.99 with no trial or introductory offer.
- `[ ]` Create the one-time consumable `openvideo.tip.annual` at $99. It must not auto-renew and must never unlock functionality.
- `[ ]` Add IAP display names, descriptions, localized renewal terms, and review screenshots. The coffee screen must state that it renews monthly until canceled and can be managed in App Store settings; the annual product must state that it is a one-time contribution.
- `[ ]` Update `TipStore` copy and comments to match the subscription/consumable split, and add a StoreKit configuration for local sandbox testing.
- `[ ]` Confirm the products are created by the intended App Store Connect owner before uploading the first build.
- `[x]` App icon assets are present.
- `[ ]` Prepare required iPhone and iPad screenshots.
- `[ ]` Write the description, keywords, category, age rating, copyright, support URL, and privacy policy URL.
- `[ ]` Set App Store availability to the United States only for v1.0.
- `[ ]` Enable “Designed for iPad” availability on Apple Silicon Macs in App Store Connect.

---

## 6. P0 — App Review Readiness

- `[ ]` Stand up a public HTTPS demo server with a read-only, public-domain sample library (MP4/HLS, image, audio). Put the manual URL and pairing PIN in the App Review notes; do not rely on Bonjour for review.
- `[ ]` Keep the demo stable through review: owned hostname and certificate, seeded media, rate limiting, no destructive endpoints, and a documented PIN rotation after review.
- `[ ]` Verify the review path end to end: enter URL manually, pair, browse, direct play, HLS, image, and direct download. Exercise conversion only if `download_jobs` is enabled.
- `[ ]` Write review notes explaining that the app is a client for a user-hosted server and that no account is created in-app.
- `[ ]` Record a short walkthrough video as a review fallback.
- `[ ]` Create a release checklist covering signing, version, privacy, screenshots, IAP, review notes, TestFlight, and phased release.
- `[ ]` Create a hotfix and rollback playbook, including the documented no-rollback reality of App Store releases.

---

## 7. P1 — TestFlight Release Workflow

| Git tag | TestFlight destination | App Store submission |
|---|---|---|
| `v1.0.0-beta.N` | Internal group only | No |
| `v1.0.0-rc.N` | Internal plus external TestFlight, optional Beta App Review | No |
| `v1.0.0` | Verify the uploaded build, then submit that same build | Yes |

- `[ ]` Add `.github/workflows/release.yml` triggered by `v*` tags.
- `[ ]` Put the release job behind the protected `production` environment.
- `[ ]` Derive the TestFlight channel from the tag suffix; do not expose prerelease tags to the App Store listing.
- `[ ]` Strip the SemVer prerelease suffix from `CFBundleShortVersionString`; keep a single monotonic `CFBundleVersion` counter such as `github.run_number + 1000`.
- `[ ]` Import the distribution certificate and provisioning profile from secrets.
- `[ ]` Archive and export with `method=app-store-connect`.
- `[ ]` Upload the build to TestFlight using the App Store Connect API key.
- `[ ]` Fail closed when signing or upload credentials are missing.
- `[ ]` Promote the same tested build to App Store review; do not rebuild.

---

## 8. P1 — Release QA

- `[ ]` Run internal TestFlight testing.
- `[ ]` Verify the functional matrix:
  - `[ ]` Bonjour discovery, pairing, manual host/port, reconnect after network change.
  - `[ ]` Direct play and HLS video, portrait/landscape/square, subtitles, and audio-only playback.
  - `[ ]` Background audio, Lock Screen controls, interruptions, headphone disconnect.
  - `[ ]` AirPlay, Picture-in-Picture, full-screen rotation and dismissal.
  - `[ ]` Image browsing, zoom, paging, save-to-Photos permission.
  - `[ ]` Direct download, converted download, pause/resume, Wi-Fi-only, expired-job retry, offline playback.
  - `[ ]` StoreKit sandbox: $9.99 monthly subscription purchase, renewal disclosure, manage/cancel path, and $99 one-time tip; no feature gating.
  - `[ ]` Capability matrix: `capability_version` 4 with and without `download_jobs`, version 3 core-only, and missing/`< 3` shows the update screen.
  - `[ ]` Endpoint API identity check: matching `server_id`, mismatched `server_id`, 404 fallback, and malformed endpoint entries.
- `[ ]` Verify VoiceOver, Dynamic Type, dark mode, and all supported orientations.
- `[ ]` Run external TestFlight testing and Beta App Review if needed.
- `[ ]` Submit the tested build to App Store review.
- `[ ]` Enable phased release after approval.

---

## 9. P2 — After the First Build

Not v1.0 blockers; do not delay TestFlight for these.

- `[ ]` Optionally create a GitHub Release from the same tag after the App Store build; it is not a v1.0 requirement.
- `[ ]` Mark beta tags as GitHub prereleases if GitHub Releases are adopted.
- `[ ]` Attach dSYM archives and checksums.
- `[ ]` Link to TestFlight and the App Store listing.
- `[ ]` Add one XCUITest smoke test target and run it on a single simulator.
- `[ ]` Commit/enable dependency automation (Dependabot or Renovate).
- `[ ]` Cache SwiftPM dependencies and build output; review macOS minutes and caching costs.
- `[ ]` Establish a crash and feedback loop through App Store Connect and TestFlight; optionally add MetricKit.
- `[ ]` Decide the release cadence.

---

## 10. First Release Sequence

1. Resolve the remaining §0 inputs: demo server owner/credentials, App Store Connect product creator, and subscription-review acceptance.
2. Close the §1 server-compatibility gaps and land the regression tests.
3. Add CI, make it required, and verify a clean checkout.
4. Add the privacy manifest and encryption declaration; publish privacy policy and support URL.
5. Create the App Store Connect record, IAPs, signing assets, and CI secrets.
6. Prepare the demo server, screenshots, metadata, and review notes.
7. Add the tag release workflow and tag `v1.0.0`.
8. Upload to TestFlight and run the §8 functional matrix.
9. Submit the tested build to App Store review.
10. Release with phased rollout.

---

## 11. Explicitly Deferred

- `fastlane match` or other signing services.
- Semantic-release or conventional-commit-driven version calculation.
- GitFlow or long-lived `/release/x.y` branches.
- A full simulator/device UI-test matrix.
- Fully automated App Store submission and release.
- macOS notarization, which is not required for App Store distribution.
- Adaptive bitrate and MPEG-DASH. Both are post-1.0 server work.

---

## 12. Definition of Done for v1.0

- `[x]` Apache-2.0 license and project hygiene files are present.
- `[x]` Core server compatibility is implemented: capability gating, endpoint advertisement, identity verification, and convert-and-download.
- `[x]` API contract v11.0.2 is implemented; gap, status, and deviation documents are current with no blocking client work.
- `[ ]` Re-audit the release candidate against the latest `contracts/openapi.yaml` before tagging `v1.0.0`.
- `[ ]` Server compatibility has explicit logging, 404 handling, and regression tests.
- `[ ]` The default branch is protected and required CI passes on a clean checkout.
- `[ ]` Tag `v1.0.0` archives and uploads to TestFlight without manual local steps.
- `[ ]` Privacy manifest, privacy policy, support page, and nutrition labels are ready.
- `[ ]` App Store Connect record, IAPs, signing assets, and metadata are ready.
- `[ ]` A demo server and review notes are available for App Review.
- `[ ]` The release QA matrix passes on the tested build.
- `[ ]` The tested build is submitted to and approved by App Store review.
- `[ ]` The release is live with phased rollout.

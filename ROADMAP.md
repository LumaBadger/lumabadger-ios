# OpenVideo iOS Release Roadmap

This document tracks the work needed to ship the OpenVideo iOS client through TestFlight and the App Store. It is intentionally lightweight: trunk-based development, tag-driven releases, and a manual App Store submission boundary.

**Legend:** `[ ]` not started · `[x]` done

## Decisions

- **License:** Apache-2.0.
- **Branching:** Trunk-based development on `main`; short-lived feature branches; no permanent `develop` branch.
- **Tagging:** Annotated SemVer tags (`v1.2.3`); the tag is the release source of truth.
- **Release boundary:** CI archives and uploads to TestFlight; App Store submission and release remain manual.
- **Artifact rule:** Build once, test that build, and promote the same build to App Store review. Do not rebuild between TestFlight and submission.
- **Scope rule:** Avoid GitFlow, `fastlane match`, semantic-release, and a full UI-test matrix unless a concrete need appears.

---

## 1. Branching and Release Model

- [ ] Protect `main`; require pull requests and passing CI.
- [ ] Protect `v*` tags from deletion or moving.
- [ ] Document the short-lived branch convention (`feat/*`, `fix/*`, `chore/*`).
- [ ] Require annotated SemVer tags created from `main`.
- [ ] Define the hotfix path: branch from the release tag, fix, tag a patch release.
- [ ] Decide whether a `release/x.y` branch is needed only for review-time hotfixes.
- [ ] Add a pull request template with a release-impact checklist.

## 2. Licensing and Project Hygiene

- [x] Add the Apache-2.0 `LICENSE` file.
- [x] Add `NOTICE` or a third-party acknowledgements file, including GRDB.
- [x] Add a short trademark policy: code is open; the OpenVideo name and icon are not automatically licensed.
- [x] Add `CONTRIBUTING.md` with a DCO or CLA decision.
- [x] Add `SECURITY.md` with a vulnerability reporting path.
- [x] Optionally add `CODE_OF_CONDUCT.md`.
- [x] Update README wording so the open-source claim matches the actual license.

## 3. Continuous Integration

### Pull request and `main` workflow

- [ ] Add `.github/workflows/ci.yml`.
- [ ] Pin the macOS runner image and Xcode version.
- [ ] Run `swift test --disable-sandbox` in `Packages/OpenVideoKit`.
- [ ] Build for `generic/platform=iOS Simulator` with `CODE_SIGNING_ALLOWED=NO`.
- [ ] Cache SwiftPM dependencies and build output.
- [ ] Cancel superseded runs with workflow `concurrency`.
- [ ] Mark the CI checks as required in branch protection.
- [ ] Verify a clean checkout passes without local state.

### Tag release workflow

- [ ] Add `.github/workflows/release.yml` triggered by `v*` tags.
- [ ] Put the release job behind a protected GitHub Environment named `production`.
- [ ] Import the App Store distribution certificate and provisioning profile from secrets.
- [ ] Archive and export with `method=app-store-connect`.
- [ ] Upload the build to TestFlight using an App Store Connect API key.
- [ ] Create the GitHub Release from the same tag.
- [ ] Attach dSYM archives and checksums.
- [ ] Confirm the workflow fails closed when signing or upload credentials are missing.

### Optional later

- [ ] Add one XCUITest smoke test target and run it on a single simulator.
- [ ] Add a scheduled dependency or security check.

## 4. Versioning

- [ ] Confirm `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` are build settings in the project.
- [ ] Derive `CFBundleShortVersionString` from the tag, stripping the leading `v`.
- [ ] Derive `CFBundleVersion` from a monotonic CI counter with a documented offset, such as `github.run_number + 1000`.
- [ ] Document that the build counter must never reset.
- [ ] Define beta tag behavior (`v1.2.3-beta.1`) and how it maps to TestFlight.
- [ ] Verify App Store Connect accepts the generated marketing version and build number.
- [ ] Stop committing manual version bumps.

Example archive override:

```bash
VERSION="${GITHUB_REF_NAME#v}"
BUILD=$((GITHUB_RUN_NUMBER + 1000))

xcodebuild archive \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD" \
  ...
```

## 5. App Store Readiness

### Account and signing

- [ ] Enroll in the Apple Developer Program.
- [ ] Complete paid apps agreements, tax, and banking setup.
- [ ] Create the App Store Connect app record with bundle ID and SKU.
- [ ] Create the App Store distribution certificate and provisioning profile.
- [ ] Create an App Store Connect API key for CI uploads.
- [ ] Store signing secrets in the protected `production` environment.
- [ ] Document certificate and profile renewal.

### Products and metadata

- [ ] Create `openvideo.tip.coffee` and `openvideo.tip.annual` in App Store Connect.
- [ ] Add IAP display names, descriptions, prices, and review screenshots.
- [ ] Prepare the app icon and required iPhone and iPad screenshots.
- [ ] Write the description, keywords, category, age rating, copyright, support URL, and privacy policy URL.
- [ ] Decide App Store availability countries.
- [ ] Decide whether the app is offered on Apple Silicon Macs as “Designed for iPad.”

### Privacy and compliance

- [ ] Add `PrivacyInfo.xcprivacy` with collected-data and required-reason API declarations.
- [ ] Audit for required-reason APIs such as `UserDefaults`, file timestamps, and disk-space checks.
- [ ] Complete App Store privacy nutrition labels.
- [ ] Set `ITSAppUsesNonExemptEncryption` to `NO` if only standard HTTPS is used.
- [ ] Verify local network and Bonjour usage descriptions.
- [ ] Audit third-party dependencies for privacy manifests.
- [ ] Publish a privacy policy and support page.

### App Review

- [ ] Provide a hosted demo OpenVideo server with sample media and review credentials, or a bundled demo mode.
- [ ] Write review notes explaining that the app is a client for a user-hosted server.
- [ ] Record a short walkthrough video as a review fallback.
- [ ] Run internal TestFlight testing.
- [ ] Run external TestFlight testing and Beta App Review if needed.
- [ ] Submit the tested build to App Store review.
- [ ] Enable phased release after approval.
- [ ] Document the no-rollback reality and the hotfix plan.

## 6. GitHub Releases

- [ ] Treat the Git tag as the release source of truth.
- [ ] Generate release notes from merged pull requests or curate them manually.
- [ ] Mark beta tags as GitHub prereleases.
- [ ] Attach dSYM archives and checksums.
- [ ] Link to TestFlight and the App Store listing.
- [ ] Keep App Store IPA attachment optional and clearly labeled.
- [ ] Verify release creation works from a clean tag.

## 7. Operational Readiness

- [ ] Establish a crash and feedback loop through App Store Connect and TestFlight; optionally add MetricKit.
- [ ] Define the minimum supported OpenVideo Server version.
- [x] Document conversion-and-download compatibility (`capability_version >= 4` plus the `download_jobs` capability).
- [x] Persist Bonjour identity plus Bonjour, LAN, external, and manual connection candidates for saved servers.
- [x] Select candidates by network context and verify `serverId` before sending a saved pairing token.
- [x] Refresh Bonjour/LAN candidates on app activation, network path changes, and failed connections.
- [x] Let users select, add, edit, or remove saved connection addresses without re-pairing.
- [ ] Implement the server endpoint contract: `network.advertised_urls` and authenticated `GET /api/v1/server/endpoints` returning `{serverId, endpoints}`.
- [ ] Document client/server API compatibility expectations.
- [ ] Create a release checklist covering signing, version, privacy, screenshots, IAP, review notes, TestFlight, and phased release.
- [ ] Create a hotfix and rollback playbook.
- [ ] Commit `Package.resolved` and enable Dependabot or Renovate.
- [ ] Verify VoiceOver, Dynamic Type, dark mode, and all supported orientations before release.
- [ ] Decide the release cadence.
- [ ] Review GitHub Actions macOS minutes and caching costs.
- [ ] Document secret rotation for the certificate, profile, and App Store Connect API key.

## 8. First Release Sequence

1. Add the Apache-2.0 license and project hygiene files.
2. Add the privacy manifest, privacy policy, and support page.
3. Create the App Store Connect record, IAPs, and signing assets.
4. Prepare the demo server and App Review notes.
5. Add the CI workflow and make it required.
6. Add the tag release workflow.
7. Tag `v1.0.0` and upload to TestFlight.
8. Test internally and externally.
9. Submit the tested build to App Store review.
10. Release with phased rollout.

## 9. Explicitly Deferred

- `fastlane match` or other signing services.
- Semantic-release or conventional-commit-driven version calculation.
- GitFlow or long-lived release branches.
- A full simulator/device UI-test matrix.
- Fully automated App Store submission and release.
- macOS notarization, which is not required for App Store distribution.

## 10. Definition of Done for v1.0

- [ ] `main` is protected and required CI passes on a clean checkout.
- [x] Apache-2.0 license and project hygiene files are present.
- [ ] Privacy manifest, privacy policy, and support page are published.
- [ ] App Store Connect record, IAPs, and signing assets are ready.
- [ ] A demo server and review notes are available for App Review.
- [ ] Tag `v1.0.0` archives and uploads to TestFlight without manual local steps.
- [ ] The tested build is submitted to and approved by App Store review.
- [ ] The release is live with phased rollout.

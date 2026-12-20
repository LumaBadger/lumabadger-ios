# iOS release checklist

## Local checks and hosted CI

Run the commands in [CONTRIBUTING.md](../CONTRIBUTING.md) and
`bash scripts/test_release_version.sh`. GitHub CI uses Xcode 26.6 on
[macos-26](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-Readme.md).
Verify **Swift tests and simulator build** from a clean checkout before
requiring that check and pull requests on `master`. Restrict `v*` creation
to maintainers and prohibit tag deletion and movement.

## Unsigned tags

Create annotated tags on tested commits merged to `master`. The
`iOS Release` workflow checks ancestry, tests the package and builds an
unsigned Release configuration for a generic iOS device. There is no signing
or upload in this workflow. Project version values are local defaults.

| Example | Marketing version | Intended audience |
| --- | --- | --- |
| v1.0.0-beta.1 | 1.0.0 | Internal testing |
| v1.0.0-rc.1 | 1.0.0 | Candidate testing |
| v1.0.0 | 1.0.0 | App Review after testing |

The build number is the run number of `.github/workflows/release.yml` plus
1000. Keep that workflow and its counter stable. Never reset the counter or
upload two binaries with the same version and build number. A rerun retains
the original number. Check the latest App Store Connect number before enabling
uploads. Stop if it is greater than or equal to the proposed number.

## Before signing or uploading

1. Confirm membership, agreements, team and the app record for `org.openvideo.ios`.
   Configure a restricted production environment. Store the distribution
   certificate, its password, provisioning profile and App Store Connect API
   credentials there. Document owners and expiry dates outside the repository.
2. Publish [privacy](privacy.md) and [support](support.md) pages, supply their
   URLs, and confirm App Store privacy answers with the final signed archive.
   This build declares no developer collection or tracking. Check the app
   manifest and bundled GRDB manifest in Xcode's archive privacy report.
   Review [Apple's required reasons](https://developer.apple.com/documentation/technotes/tn3183-adding-required-reason-api-entries-to-your-privacy-manifest)
   for preferences, app-container file metadata, displaying disk space and
   checking capacity before downloads. Reassess the
   [export declaration](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations)
   when dependencies or encryption change.
3. Before enabling distribution, add an approved signing step in the same
   workflow. Import the certificate into a temporary keychain, install the
   matching profile and archive with the validated version and build.
   Export using `app-store-connect`. Fail if credentials are missing.
   Upload only the signed build to the intended TestFlight group. Remove
   temporary credentials afterward.
4. Complete the device matrix in [ROADMAP.md](../ROADMAP.md). Manually submit
   the exact tested stable build with the review server instructions. Keep
   reviewer credentials out of source control.

## Hotfixes

Branch from the affected release tag, reproduce the issue and add a regression
test. Merge through a PR to `master`, then tag the tested patch commit.
Pause a phased rollout when appropriate. Prepare a corrected build for review
instead of reusing a published tag or build number.

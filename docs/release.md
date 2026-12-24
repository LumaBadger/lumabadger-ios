# iOS release checklist

## Maintainer tasks before RC2

- Register `org.lumabadger.player` with team `5Y7M2F6HK3`. Confirm availability of
  LumaBadger Player in App Store Connect and select the new identifier before upload.
- Configure Buy a Coffee (`lumabadger.tip.coffee`, US $9.99) and Year of Coffee
  (`lumabadger.tip.annual`, US $99) as consumables. Test both in the sandbox.
- Verify public access to [privacy](https://lumabadger.org/privacy/)
  and [support](https://lumabadger.org/support/)
  after the server repository deploys GitHub Pages from `master`. Confirm
  all three contact addresses receive mail before submitting the app.
- Recheck branch protections and Actions after transfer. Test fresh discovery,
  pairing and downloads on a device. The local unsigned build requires a separate
  signed archive for TestFlight.

## Local checks and hosted CI

Run `./scripts/verify.sh` on a Mac before merging. Record the tested commit,
Xcode version and result in the PR. The script runs the contract audit,
release version tests, Swift package tests and an unsigned simulator build.
Set `LUMABADGER_DERIVED_DATA` to override the reusable Xcode build directory.

On GitHub, require **Workflow lint**, **Release version tests** and
**Audit contract coverage** once they pass on Ubuntu. Remove the retired
**Swift tests and simulator build** requirement. The local builds have no
GitHub check status. Restrict `v*` creation to maintainers and prohibit
tag deletion and movement.

## RC2 handoff

Check the [device QA list](../ROADMAP.md#8-p1-release-qa) with a paired RC1
upgrade and a fresh install. Confirm the deployed support and privacy pages
open from Settings → About before distributing the candidate.

Review the [candidate notes](../CHANGELOG.md) and check new commits against
the [DCO policy](../CONTRIBUTING.md#developer-certificate-of-origin-dco).
Existing RC2 history is exempt. Preserve sign-offs when merging
`release/1.0.0-rc.2` into `master`. Wait for green CI on the merged commit and
confirm the matching server candidate installs from PyPI. Record both SHAs
and tag the tested iOS commit on `master` as `v1.0.0-rc.2`. Verify the
unsigned device build reports version `1.0.0` and the expected build number.

## Unsigned release verification

Before tagging, run the following on a clean checkout of the intended
`master` commit. Supply the proposed tag and expected **workflow run number**
for `iOS Release`. For example, run 3 verifies build 1003.

```bash
./scripts/verify-release.sh v1.0.0-rc.3 3
```

This repeats development checks and builds an unsigned Release app for
a generic device. It verifies the bundle version, identity, Bonjour service,
privacy manifest and notices. Record the SHA and result before creating
an annotated tag. The Ubuntu tag workflow validates ancestry, tag format
and contracts and reports the actual version and build in its summary.
If the run number differs, repeat local verification with the actual number
on the tagged commit before signing. Neither step signs or uploads an app.

The local release script compares the bundled `THIRD_PARTY_NOTICES.md` with the
[repository copy](../THIRD_PARTY_NOTICES.md). Keep dependency notices above
the “Updating This File” heading, where the app stops displaying the document.

Before pairing a server, open **Settings → About → Privacy Policy** and
**Settings → About → Support**. Verify both pages are readable and the
support contact opens a draft addressed to the correct recipient. Check the
public URLs in App Store Connect from a signed-out browser.

During device QA, open **Settings → About → Third-Party Licenses** in airplane
mode and verify that the full GRDB copyright and MIT terms are readable.

| Example | Marketing version | Intended audience |
| --- | --- | --- |
| v1.0.0-beta.1 | 1.0.0 | Internal testing |
| v1.0.0-rc.2 | 1.0.0 | Candidate testing |
| v1.0.0 | 1.0.0 | App Review after testing |

The build number is the run number of `.github/workflows/release.yml` plus
1000. Keep that workflow and its counter stable. Never reset the counter or
upload two binaries with the same version and build number. A rerun retains
the original number. Check the latest App Store Connect number before enabling
uploads. Stop if it is greater than or equal to the proposed number.

## Before signing or uploading

1. Confirm membership, agreements, team and the app record for `org.lumabadger.player`.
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
3. For future automated distribution, use a separate approved macOS
   signing environment. Import the certificate into a temporary keychain, install the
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

An App Store release cannot roll back installed copies. Verify the patch
on affected devices and track adoption of the replacement build.

## Local StoreKit testing

In Xcode, edit the app scheme locally. Under Run → Options → StoreKit
Configuration select the repository’s `LumaBadger.storekit`. Keep the file
out of the app target. Buy a Coffee (`lumabadger.tip.coffee`, US $9.99) and
Year of Coffee (`lumabadger.tip.annual`, US $99) are repeatable consumables.
Check localized prices, successful purchases, cancellation, pending approval,
repeat purchases and unchanged access to all features. Set the configuration
back to None before testing the matching App Store Connect sandbox products.

## Submission and review notes

Verify screenshots, privacy and support URLs, both IAP records and their
review screenshots. Confirm the tested TestFlight version and build. Choose
the rollout plan and assign someone to monitor failures and pause any phased
release. Fill in the following notes privately in App Store Connect after
testing the read-only public-domain library from outside the LAN. Confirm
PIN validity for review and include a contact for replacement access.

> LumaBadger connects to a user-hosted media server. No in-app account is
> created. Add a server manually using [HTTPS demo URL] and pair with [PIN].
> Browse the sample library, play video and audio, open an image and download
> a clip for offline playback. Both tips are optional one-time purchases.
> Every feature works without payment. Email support@lumabadger.org for access.

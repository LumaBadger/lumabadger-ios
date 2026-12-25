# Contributing to LumaBadger iOS

Thank you for interest in improving the LumaBadger iOS client. This guide covers
the contribution workflow, local setup, and the developer certificate we require.

## Code of Conduct

Participation is governed by [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).

## Developer Certificate of Origin (DCO)

Every new contribution commit requires a sign-off under the
[Developer Certificate of Origin 1.1](https://developercertificate.org/).
This applies to maintainers and contributors, including documentation changes
and new RC2 fixes. By signing off, you certify that you have the right to
submit the contribution under the [Apache License 2.0](LICENSE). No separate
contributor agreement or copyright assignment is required.

**Existing history is exempt.** The RC2 history through
`908e0324893c6fbe0eaa0afa0f28f7d9abba710e` (inclusive) may be merged
and released as-is. Do not rewrite existing commits to add retroactive
sign-offs. Review only new commits for compliance.

```bash
git commit -s -m "Update the installation guide"
```

Git adds a public trailer using your configured name and email address:

```text
Signed-off-by: Your Name <you@example.com>
```

Check the identity before committing. Sign off only for yourself. Reviewers
should check new commits before merging. Preserve sign-offs when squashing
and sign off the resulting commit. The full certificate appears below.

## Local Setup

Requirements:

- macOS with Xcode 16 or later (Swift 6 toolchain, iOS 17 SDK)
- The repository checked out at the root

Run `./scripts/verify.sh` from the repository root on a Mac. It checks the
contract and release versions, runs the LumaBadgerKit tests and compiles
the app for the iOS simulator. Ubuntu CI checks the workflows, contract
and release version rules on every PR and push to master.

For local unsigned device builds, version rules, hotfixes and the external
signing checklist, see [Release setup](docs/release.md).

## Local pre-push checks

Run `make install-hooks` once per clone and again after hook changes.
This installs a local copy of `scripts/pre-push` and preserves unrelated hooks.
Every ordinary push runs `make verify` once against the current working tree.
Check out the branch you intend to push and keep the tree clean for accurate
results. A failed check stops the push.

Pushing a `v*` tag runs `make verify-release` instead, which includes the
development checks. Check out the tagged commit first. For Player, supply
the expected iOS Release workflow run number, one tag per push. For example,
`make verify-release TAG=v1.0.0-rc.3 RUN_NUMBER=3` tests build 1003 locally.
When ready to publish a tag, set `RUN_NUMBER` in the environment of the
Git push command. See [release setup](docs/release.md).

## Before You Open a Pull Request

- Run the tests above; they must pass.
- Keep the change focused and match the surrounding code style.
- Update documentation when behavior, API contracts, or setup steps change.
  `README.md`, `AGENTS.md`, `ROADMAP.md`, and `contracts/README.md` are the
  primary documents. Contract work must also update
  `contracts/implementation-status.md`, `contracts/gap-report.md`, and
  `contracts/deviations.md` when applicable.
- Use a short-lived branch named `feat/*`, `fix/*`, or `chore/*` and target
  `master`.

## API Contract Changes

`contracts/openapi.yaml` is owned by the server and is the source of truth for
the client/server wire format. Do not hand-edit it to invent or change server
behavior; update the server contract first and copy it into this repository.

When the contract changes:

- Read `contracts/CHANGELOG.md`, especially breaking entries.
- Re-audit every operation and schema in `contracts/gap-report.md`.
- Implement all `PARTIAL`, `DIVERGENT`, and `MISSING` items; replace outdated
  shapes in place without compatibility shims or dual-decoding paths.
- Update `contracts/implementation-status.md` with the implemented version and
  file:line references.
- Record unresolved spec problems in `contracts/deviations.md` and do not add
  a local workaround.
- Update or add wire-format tests and run the full package suite.

## Commit Messages

Use an imperative subject line of about 50 characters, for example
"Classify download storage failures". Add a body when the reason is not obvious.
Sign off new commits as described in the [DCO policy](#developer-certificate-of-origin-dco).

## Reporting Problems and Security Issues

Open a GitHub issue for bugs and feature requests. Do not report security
vulnerabilities in public issues; follow [SECURITY.md](SECURITY.md).

## Developer Certificate of Origin 1.1

```
By making a contribution to this project, I certify that:

(a) The contribution was created in whole or in part by me and I
    have the right to submit it under the open source license
    indicated in the file; or

(b) The contribution is based upon previous work that, to the best
    of my knowledge, is covered under an appropriate open source
    license and I have the right under that license to submit that
    work with modifications, whether created in whole or in part
    by me, under the same open source license (unless I am
    permitted to submit under a different license), as indicated
    in the file; or

(c) The contribution was provided directly to me by some other
    person who certified (a), (b) or (c) and I have not modified
    it.

(d) I understand and agree that this project and the contribution
    are public and that a record of the contribution (including all
    personal information I submit with it, including my sign-off) is
    maintained indefinitely and may be redistributed consistent with
    this project or the open source license(s) involved.
```

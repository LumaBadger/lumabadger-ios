# Contract Audit Procedure

Every change to `contracts/openapi.yaml` requires a fresh audit of the whole contract before the change is merged or released. The server owns the spec; this repository owns the proof that the client implements it.

## When the audit is required

- A server handoff updates `contracts/openapi.yaml`.
- Any pull request that touches `contracts/openapi.yaml`.
- Before merging to the default branch and before creating a release tag.

## Automated gate

```sh
ruby scripts/contract_audit.rb
ruby scripts/contract_audit.rb --base <merge-base>
```

The first form checks the repository as it stands. The second form also fails when `contracts/openapi.yaml` changed in the branch but `contracts/gap-report.md` and `contracts/implementation-status.md` did not, which is the change-coupled rule that prevents an unaudited spec from landing.

`.github/workflows/contract-audit.yml` runs the gate on pull requests that touch `contracts/`, on pushes to `master`, and on `v*` tags, so both merging and releasing are covered.

The script is offline and dependency-free (Ruby standard library only). It checks that:

1. The contract version agrees across `openapi.yaml`, `CHANGELOG.md`, `gap-report.md` (title and `Contract:` line), `implementation-status.md` (title and implemented version), and `contracts/README.md`.
2. Every operation and every component schema in the spec has an `IMPLEMENTED` row in `implementation-status.md`.
3. No row in `implementation-status.md` still reads `PARTIAL`, `DIVERGENT`, `MISSING`, or any other unfinished state.
4. Every operation path and every schema name is covered in `gap-report.md`, and the scope line counts match the spec.
5. When the spec changed in the branch, `gap-report.md` and `implementation-status.md` changed with it.

## Manual audit

The script proves coverage and consistency. A human still has to confirm that the client behaves as the spec describes.

1. Read the `contracts/CHANGELOG.md` entry for the new version and list every changed operation, schema, field, enum, status code, and error code.
2. For each item, find the client type or decoder, the API wrapper, and the wire-format test that covers it.
3. Update the client in place. Both projects are pre-1.0: replace outdated shapes instead of adding compatibility shims, deprecated aliases, or dual-decoding paths.
4. Update the wire-format fixtures and tests in the same change.
5. Rewrite the affected `gap-report.md` rows to their final status, and record unresolved spec problems in `deviations.md` instead of working around them.
6. Update the `implementation-status.md` rows with the status and the `file:line` reference, and bump the implemented contract version.
7. Verify:

   ```sh
   cd Packages/LumaBadgerKit && swift test --disable-sandbox
   ruby scripts/contract_audit.rb
   ```

8. Commit with the message format `api: <summary> (contract vX.Y.Z)`.

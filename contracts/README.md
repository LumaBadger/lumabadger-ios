# API Contract

`contracts/openapi.yaml` is the canonical API contract, owned by the server
team. This client implements it and does not redefine it. The currently
implemented contract version is **v11.5.1**, recorded in
`implementation-status.md`.

## Document roles

- `openapi.yaml`: authoritative endpoints, parameters, bodies, schemas, enums,
  timestamps, and error responses.
- `CHANGELOG.md`: contract versions and breaking changes.
- `gap-report.md`: audit mapping every operation and schema to the Swift code.
- `implementation-status.md`: implemented contract version with `IMPLEMENTED`
  rows and file:line references.
- `deviations.md`: unresolved spec ambiguities, evidence, client impact, and
  proposed server fixes.
- `AUDIT.md`: the contract audit procedure and the automated gate that must
  pass before any contract change is merged or released.

## Versioning

Contract versioning: MAJOR.MINOR.PATCH following SemVer pre-1.0 conventions.
While the major is 0, MINOR bumps may contain breaking changes to request
and response shapes. PATCH is always backward-compatible. Version 1.0.0 will
be the stable, frozen contract.

Both projects are pre-1.0. Breaking changes are expected. When you update
`openapi.yaml`, read `contracts/CHANGELOG.md` for the list of breaking changes
since the version recorded in `implementation-status.md`.

## Rules

1. `openapi.yaml` is authoritative. Never invent an endpoint, field, enum
   case, or status code. If the spec does not cover something, record it in
   `deviations.md`, implement the unaffected items, and do not ship a silent
   local workaround.
2. Property names must match the spec exactly. This contract uses snake_case
   JSON keys. The client may use `.convertFromSnakeCase`, but every custom
   `CodingKeys` entry must use the converted camel-case name and wire-format
   tests must prove the key mapping.
3. The spec describes the wire format. Field names in the spec are the JSON
   keys the server sends.
4. When a spec change breaks existing client code, update the client code in the
   same change. Both projects are pre-1.0: replace outdated shapes in place.
   Do not add compatibility shims, deprecated aliases, fallback keys, or dual
   decoding paths. Update wire-format tests and `implementation-status.md` in
   the same change.
5. Commit each logical group (for example models, endpoints, tests) after its
   tests pass. Message format: `api: <summary> (contract vX.Y.Z)`.
6. `deviations.md` entries need: spec location, the problem, evidence, your
   proposed spec change, and the impact on the client.

## Workflow

1. Server pushes an updated `contracts/` to this repo.
2. Client runs a gap analysis, writes `gap-report.md`.
3. Client implements each gap in dependency order, commits logical groups, and
   updates `implementation-status.md` as it goes.
4. Client opens a PR. CI (build + test) must pass.
5. Any spec problem goes to `deviations.md`, not a local workaround.
6. Client re-audits every operation and schema and updates `gap-report.md` to
   final status before the contract work is complete.
7. `ruby scripts/contract_audit.rb` must pass before the change is merged or
   released. See `AUDIT.md` for the full procedure and the CI gate.


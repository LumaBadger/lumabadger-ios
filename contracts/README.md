# API Contract

`contracts/openapi.yaml` is the canonical API contract, owned by the server
team. This client implements it and does not redefine it.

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
   case, or status code. If the spec doesn't cover something, write it to
   `deviations.md` and use the closest documented behavior.
2. Property names must match the spec exactly. Do not apply   `.convertFromSnakeCase` unless the spec's property names are snake_case.
3. The spec describes the wire format. Field names in the spec are the JSON
   keys the server sends.
4. When a spec change breaks existing client code, update the client code in
   the same change. Do not add compatibility shims or dual paths.
5. One commit per endpoint or schema change. Message format:
   `api: <summary> (contract vX.Y)`.
6. `deviations.md` entries need: spec location, the problem, evidence, your
   proposed spec change, and the impact on the client.

## Workflow

1. Server pushes an updated `contracts/` to this repo.
2. Client runs a gap analysis, writes `gap-report.md`.
3. Client implements each gap, one commit per gap, updating
   `implementation-status.md` as it goes.
4. Client opens a PR. CI (build + test) must pass.
5. Any spec problem goes to `deviations.md`, not a local workaround.


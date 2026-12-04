# Contract Deviations

Entries here record places where `contracts/openapi.yaml` is ambiguous, internally
inconsistent, or not cleanly expressible in Swift. Per `contracts/README.md`, each
entry lists the spec location, the problem, evidence, a proposed spec change, and
the impact on the client. These are requests to the server/spec owners; the spec
remains authoritative until a change lands there.

---

## D1 — Playback session `201` response is a discriminated `oneOf`

**Spec location:** `paths./api/v1/playback/session.post.responses.201.content.application/json.schema`
(`oneOf: DirectPlaybackResponse | HlsPlaybackResponse`, discriminated by `mode: direct|hls`).

**Problem:** The `201` body is a discriminated union whose two members have
different required fields (`stream_url` for direct; `playlist_url`, `remux`,
`audio_only`, `session_id`, `start_seconds` for HLS). Swift `Codable` has no
native discriminated-`oneOf` support, so the client cannot decode it directly
into two typed cases without hand-writing a discriminator decoder. Any client
that instead models a single lenient struct silently drops the requirements that
only apply to one branch, which makes the contract unenforceable on the client
side.

**Evidence:**
- Spec: `components.schemas.DirectPlaybackResponse` and
  `components.schemas.HlsPlaybackResponse`; `POST /api/v1/playback/session`
  `201` response `oneOf`.
- Client: `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:6`
  collapses both branches into one `PlaybackSessionResponse` with optional
  `url`/`streamUrl`/`playlistUrl`; it decodes neither `remux`, `audio_only`, nor
  `start_seconds`, and does not validate `mode` against the discriminator.
- See `contracts/gap-report.md` rows for `DirectPlaybackResponse`,
  `HlsPlaybackResponse`, and the `Playback 201 oneOf response union`.

**Proposed spec change:** Keep a single `mode` discriminator but publish a
flattened response schema so a conforming client can decode one concrete object:
replace the `oneOf` at `201` with `PlaybackResponse` holding required `mode`
plus the union of branch fields as `required` where mode-independent and
`nullable` where mode-specific. (Equivalently, retain `oneOf` for documentation
but add a non-`oneOf` `PlaybackResponse` schema as the normative wire shape.)
If `oneOf` must stay, add `discriminator: {propertyName: mode, mapping: {...}}`
and call out that clients must switch on `mode` before decoding branch fields.

**Impact on client:** Until resolved, the client keeps a lenient merged struct.
That is why `remux`, `audio_only`, and `start_seconds` are absent from
`PlaybackSession` and why a malformed response surfaces only as
`APIError.decodingFailed("Playback response did not include a stream URL.")`
rather than a precise schema error. Resolving D1 lets the client model
`DirectPlaybackResponse`/`HlsPlaybackResponse` as typed cases and validate
`mode`.

---

## D2 — `BrowseListing.limit` is nullable while sibling listings are not

**Spec location:** `components.schemas.BrowseListing.properties.limit`
(also affects `BrowseListing`'s `required` list).

**Problem:** `BrowseListing.limit` is declared `type: [integer, "null"]`
(`default: 200`), but the structurally parallel `DownloadListing` and
`HistoryListing` declare `limit` as a non-null `integer` with the same
`required`/`default` treatment. The inconsistency forces Swift clients to make
`limit` optional on one model and non-optional on the others, even though the
server behavior (a page size) is identical. A required-but-nullable field also
cannot be represented as non-optional in a synthesized `Codable` model without
special-casing.

**Evidence:**
- Spec: `contracts/openapi.yaml` `BrowseListing` declares
  `limit: type: [integer, "null"]` (lines ~1242-1245) and lists `limit` as
  required (line ~1237); `DownloadListing` declares `limit: type: integer`
  (lines ~1398-1400); `HistoryListing` declares `limit: type: integer`
  (lines ~1445-1447).
- Client: `contracts/gap-report.md` recommends a single `BrowseListing` model;
  the nullable/non-nullable split blocks sharing one pagination model and one
  `limit` type across browse, downloads, and history.

**Proposed spec change:** Make `BrowseListing.limit` a non-null `integer`
(default `200`), matching `DownloadListing.limit` and `HistoryListing.limit`.
If “no limit” must be expressible, use a documented sentinel (e.g. `0`) or a
separate query parameter, and apply it consistently to all three listings.

**Impact on client:** Low once normalized. Today the browse gap report already
requires a new `BrowseListing` model; keeping `limit` nullable would force an
`Int?` that differs from the downloads/history models and from the query
parameter type. Aligning the spec lets the client use one `Int` pagination
shape and one shared listing envelope.

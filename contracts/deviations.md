# Contract Deviations and Ambiguities — API v11.0.1

## D1 — Playback response is a discriminated `oneOf` union

- Spec location: `contracts/openapi.yaml:505-512` (`POST /api/v1/playback/session` 201 response), schemas at `contracts/openapi.yaml:1312-1329` (`DirectPlaybackResponse`) and `contracts/openapi.yaml:1451-1472` (`HlsPlaybackResponse`).
- Problem: The 201 response is a `oneOf` with an explicit `mode` discriminator. This is valid OpenAPI and unambiguous on the wire, but it is not representable as one synthesized Swift `Codable` struct. A client must inspect `mode` before choosing the concrete shape.
- Evidence: `mode` is `const: direct` or `const: hls`, and the response mapping names both schemas. The client therefore decodes a private mode envelope and then decodes the matching public response model.
- Proposed spec change: None required for correctness. If generated-client ergonomics matter to the server team, publish one response object with `mode` plus optional mode-specific fields, or keep the union and treat the envelope as an expected client responsibility.
- Client impact: `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:6` and `:214` handle the envelope and expose `PlaybackSession`. No server-side fix is needed for this item.

## D2 — `BrowseListing.limit` is nullable while other list envelopes are not

- Spec location: `contracts/openapi.yaml:1236-1265` (`BrowseListing`), compared with `contracts/openapi.yaml:1431-1450` (`HistoryListing`) and `DownloadListing` at `contracts/openapi.yaml:1404-1420`.
- Problem: `BrowseListing.limit` is declared as `type: [integer, "null"]` with `default: 200`, while `HistoryListing.limit` and `DownloadListing.limit` are required non-null integers with the same default. The contract does not explain when browse would return `null`, so pagination consumers cannot rely on a consistent invariant.
- Evidence: All three listings require `limit`, but only `BrowseListing` permits an explicit JSON `null`. The client now models browse `limit` as optional while history and download `limit` remain non-optional integers.
- Proposed spec change: Make `BrowseListing.limit` a non-null integer with `default: 200`, matching the other list envelopes. If `null` is intentional for the virtual root or an unbounded listing, document that condition and add a corresponding regression test.
- Client impact: `Packages/OpenVideoKit/Sources/OpenVideoCore/MediaSource.swift:21` accepts `null` for browse and preserves the value when present. No client workaround or dual decoding path is used. A server-side contract clarification is still needed.

## No other deviations

No additional undocumented endpoint, field, enum, request body, response schema, or status code is used by the client. Closed enums fail decoding, open capability strings remain strings, and error responses use the single documented envelope.

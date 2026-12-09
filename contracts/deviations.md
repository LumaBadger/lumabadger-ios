# Contract Deviations and Ambiguities — API v11.1.0

## D1 — Playback response is a discriminated `oneOf` union

- Spec location: `contracts/openapi.yaml:505-512` (`POST /api/v1/playback/session` 201 response), schemas at `contracts/openapi.yaml:1312-1329` (`DirectPlaybackResponse`) and `contracts/openapi.yaml:1451-1472` (`HlsPlaybackResponse`).
- Problem: The 201 response is a `oneOf` with an explicit `mode` discriminator. This is valid OpenAPI and unambiguous on the wire, but it is not representable as one synthesized Swift `Codable` struct. A client must inspect `mode` before choosing the concrete shape.
- Evidence: `mode` is `const: direct` or `const: hls`, and the response mapping names both schemas. The client therefore decodes a private mode envelope and then decodes the matching public response model.
- Proposed spec change: None required for correctness. If generated-client ergonomics matter to the server team, publish one response object with `mode` plus optional mode-specific fields, or keep the union and treat the envelope as an expected client responsibility.
- Client impact: `Packages/OpenVideoKit/Sources/OpenVideoNetwork/OpenVideoAPIClient.swift:6` and `:214` handle the envelope and expose `PlaybackSession`. No server-side fix is needed for this item.

## No other open deviations

D2 (`BrowseListing.limit` nullable) was resolved by contract v11.0.2 and removed. No additional undocumented endpoint, field, enum, request body, response schema, or status code is used by the client. Closed enums fail decoding, open capability strings remain strings, and error responses use the single documented envelope.

## V11.1.0 status-polling behavior

- `GET /api/v1/playback/{session_id}` is the documented status operation; the client uses it only for detached HLS resume preparation and treats HTTP `404` as an expired session.
- `produced_seconds` is the produced segment duration relative to the session's `start_seconds`, not the full media duration. Resume polling compares it directly against the requested resume target because new sessions start at `start_seconds = 0`.
- Status polling is itself session activity, so it refreshes the idle timeout without a separate keepalive flag. Polling stops on `completed` or `failed` and when the player is paused, closed, replaced, or superseded.
- `expires_in_seconds` describes the remaining idle timeout before the status request refreshed it; the client does not use it as a resume deadline.

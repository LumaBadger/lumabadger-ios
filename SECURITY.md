# Security Policy

## Supported Versions

During release testing, security fixes target the active 1.0 candidate,
currently `1.0.0-rc.2`. Each new candidate supersedes the previous one.
After 1.0.0 ships, fixes target the latest stable 1.0.x release. Earlier
development releases, including 0.9.0, are unsupported.

## Reporting a Vulnerability

Please report security issues privately. Do not open a public issue, pull
request, or discussion for a vulnerability.

Preferred: use GitHub's private vulnerability reporting for this repository
(Security tab, "Report a vulnerability"). If that is unavailable, email
[security@lumabadger.org](mailto:security@lumabadger.org).

Include, when you can:

- The affected version or commit.
- Steps to reproduce, with the smallest configuration that shows the issue.
- The impact you observed and any proof of concept.
- Whether the issue requires a malicious server, a local network attacker, or
  physical device access.

We aim to acknowledge reports within 5 business days and to keep you informed
as a fix is developed. Please allow reasonable time to remediate before public
disclosure, and coordinate disclosure timing with the maintainer.

## Scope

This repository is the iOS and iPadOS client. In scope:

- Handling of pairing tokens, server credentials, and saved connection data.
- Trust decisions during Bonjour discovery, connection address selection, and
  server identity verification.
- API contract conformance for credential-bearing requests and media access,
  including trust in only contract-defined endpoints and server identities.
- Local file handling for downloads and converted artifacts.
- Playback URL construction and authenticated media requests.
- StoreKit transaction verification.

Out of scope:

- Vulnerabilities in LumaBadger Server itself; report those to the server
  project.
- API contract ambiguities or server conformance defects; record them in
  `contracts/deviations.md` and report them to the server project.
- Vulnerabilities in iOS, AVFoundation, or other Apple frameworks; report those
  to Apple.
- Issues that require a jailbroken device or an attacker who already controls
  the device.

## Client Trust Model

The client connects to a user-hosted server. It verifies the saved server's
stable `serverId` before sending a pairing token and never silently downgrades
HTTPS to HTTP. A malicious or compromised server can serve arbitrary media; the
client does not sandbox server-provided content beyond normal AVFoundation and
URLSession behavior. Treat servers you do not control with the same caution you
would apply to any remote media source.

The canonical API boundary is `contracts/openapi.yaml`. The client sends
credentials only to addresses derived from Bonjour, the user-entered address,
or the authenticated server-advertised endpoint list. A contract deviation or
server conformance defect does not justify sending credentials to an
undocumented endpoint or trusting an unverified server identity.

## Dependency Security

Third-party dependencies are pinned in `Packages/LumaBadgerKit/Package.resolved`
and listed with their licenses in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
Report a dependency vulnerability that affects this client through the private
channel above as well.

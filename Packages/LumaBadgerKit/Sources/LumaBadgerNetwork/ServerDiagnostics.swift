import Foundation
import OSLog

/// Diagnostic logging for server compatibility and endpoint discovery.
public enum ServerDiagnostics {
    public static let logger = Logger(subsystem: "org.lumabadger.player", category: "server")

    /// The server answered the endpoint API with 404, so it advertises no
    /// endpoints of its own.
    public static func logNoAdvertisedEndpoints() {
        logger.debug("Server advertises no endpoints (HTTP 404).")
    }

    /// The endpoint API could not be read. The client keeps the addresses it
    /// already knows.
    public static func logEndpointLookupFailure(_ error: Error) {
        logger.debug("Advertised endpoint lookup failed: \(error.localizedDescription, privacy: .public)")
    }

    /// The server does not meet the client's capability requirements. The
    /// server version and capability version are recorded for support.
    public static func logCapabilityMismatch(
        serverVersion: String?,
        capabilityVersion: Int?,
        reason: String
    ) {
        logger.notice(
            "Capability mismatch: server version \(serverVersion ?? "unknown", privacy: .public), capability_version \(capabilityVersion.map(String.init) ?? "missing", privacy: .public). \(reason, privacy: .public)"
        )
    }

    /// The server is supported but older than the capability version the
    /// client was built against.
    public static func logOlderCapabilityVersion(
        serverVersion: String?,
        capabilityVersion: Int?
    ) {
        logger.debug(
            "Older server: version \(serverVersion ?? "unknown", privacy: .public), capability_version \(capabilityVersion.map(String.init) ?? "missing", privacy: .public)."
        )
    }
}

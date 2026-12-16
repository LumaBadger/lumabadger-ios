import Foundation
import OSLog

/// Diagnostic logging for server compatibility and endpoint discovery.
public enum ServerDiagnostics {
    public static let logger = Logger(subsystem: "org.openvideo.ios", category: "server")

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
}

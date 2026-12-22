import Foundation

/// The client's capability requirements for a server.
public enum ServerCapabilityCompatibility {
    /// The lowest `capability_version` this client supports.
    public static let minimumSupportedCapabilityVersion = 3

    /// The `capability_version` the client was built against.
    public static let implementedCapabilityVersion = 6

    /// How the server's capabilities differ from what the client expects.
    public enum Mismatch: Equatable, Sendable {
        /// The server reports a `capability_version` below the client's floor.
        case unsupportedCapabilityVersion(Int)

        /// The server does not report a `capability_version` at all.
        case missingCapabilityVersion

        /// The server is supported but older than the capability version the
        /// client was built against.
        case olderCapabilityVersion(Int)
    }

    /// Whether the client can talk to a server with the reported
    /// `capability_version`.
    public static func isSupported(capabilityVersion: Int?) -> Bool {
        guard let capabilityVersion else { return false }
        return capabilityVersion >= minimumSupportedCapabilityVersion
    }

    /// The mismatch for a reported `capability_version`, or `nil` when the
    /// server matches the capability version the client was built against.
    public static func mismatch(capabilityVersion: Int?) -> Mismatch? {
        guard let capabilityVersion else { return .missingCapabilityVersion }
        if capabilityVersion < minimumSupportedCapabilityVersion {
            return .unsupportedCapabilityVersion(capabilityVersion)
        }
        if capabilityVersion < implementedCapabilityVersion {
            return .olderCapabilityVersion(capabilityVersion)
        }
        return nil
    }

    /// Records the server version and capability version when the server does
    /// not meet the client's requirements.
    public static func logMismatch(
        serverVersion: String?,
        capabilityVersion: Int?,
        mismatch: Mismatch
    ) {
        switch mismatch {
        case .unsupportedCapabilityVersion, .missingCapabilityVersion:
            ServerDiagnostics.logCapabilityMismatch(
                serverVersion: serverVersion,
                capabilityVersion: capabilityVersion,
                reason: reason(for: mismatch)
            )
        case .olderCapabilityVersion:
            ServerDiagnostics.logOlderCapabilityVersion(
                serverVersion: serverVersion,
                capabilityVersion: capabilityVersion
            )
        }
    }

    /// Records the mismatch for a server that answered with server info.
    public static func logMismatchIfNeeded(serverInfo: ServerInfo) {
        guard let mismatch = mismatch(capabilityVersion: serverInfo.capabilityVersion) else { return }
        logMismatch(
            serverVersion: serverInfo.version,
            capabilityVersion: serverInfo.capabilityVersion,
            mismatch: mismatch
        )
    }

    private static func reason(for mismatch: Mismatch) -> String {
        switch mismatch {
        case .unsupportedCapabilityVersion(let version):
            return "capability_version \(version) is below the supported floor \(minimumSupportedCapabilityVersion)"
        case .missingCapabilityVersion:
            return "the server did not report capability_version"
        case .olderCapabilityVersion(let version):
            return "capability_version \(version) is older than the implemented capability version \(implementedCapabilityVersion)"
        }
    }
}

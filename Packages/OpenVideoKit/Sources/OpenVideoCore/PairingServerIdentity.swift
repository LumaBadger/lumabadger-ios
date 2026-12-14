/// Compares the server identity reported while pairing with the identity the
/// paired address reports, and decides which identity to persist.
public enum PairingServerIdentity {
    /// Whether the identity reported by the pairing response agrees with the
    /// identity the paired address currently reports.
    ///
    /// A missing identity never conflicts: servers older than contract v11.3.0
    /// do not report one in the pairing response, and the identity probe can
    /// fail while the address is still reachable.
    public static func isConsistent(pairingServerID: String?, probedServerID: String?) -> Bool {
        guard let pairingServerID, let probedServerID else { return true }
        return pairingServerID == probedServerID
    }

    /// The identity to persist for a paired server.
    ///
    /// The pairing response wins because it identifies the server that issued
    /// the token. The probed identity is the fallback for servers that do not
    /// report one, and the stored identity is kept when neither is known.
    public static func resolvedIdentity(
        pairingServerID: String?,
        probedServerID: String?,
        storedServerID: String?
    ) -> String? {
        pairingServerID ?? probedServerID ?? storedServerID
    }
}

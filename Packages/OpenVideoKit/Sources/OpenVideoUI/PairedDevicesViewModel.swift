#if canImport(UIKit)
import Foundation
import Observation
import OpenVideoCore
import OpenVideoNetwork

/// Loads and revokes devices paired with the active server.
@MainActor
@Observable
public final class PairedDevicesViewModel {
    public private(set) var devices: [PairedDevice] = []
    public private(set) var isLoading = false
    public private(set) var revokingDeviceID: String?
    public var errorMessage: String?

    public let currentDeviceID: String?

    private let client: OpenVideoAPIClient

    public init(client: OpenVideoAPIClient, currentDeviceID: String? = nil) {
        self.client = client
        self.currentDeviceID = currentDeviceID
    }

    public func isCurrentDevice(_ device: PairedDevice) -> Bool {
        guard let currentDeviceID else { return false }
        return device.id == currentDeviceID
    }

    public func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            devices = try await client.pairedDevices()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func revoke(_ device: PairedDevice) async {
        guard revokingDeviceID == nil else { return }
        revokingDeviceID = device.id
        defer { revokingDeviceID = nil }
        do {
            try await client.revokeDevice(id: device.id)
            devices.removeAll { $0.id == device.id }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
#endif

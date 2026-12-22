import Foundation

/// Reads the endpoint list a server advertises and classifies the outcome.
public enum AdvertisedEndpointLookup {
    public enum Outcome {
        /// The server advertised one or more endpoints.
        case advertised(ServerEndpointsResponse)
        /// The server answered 404, so it advertises no endpoints of its own.
        case noneAdvertised
        /// The endpoint list could not be read.
        case failed(Error)
    }

    /// Fetches the advertised endpoints. A 404 means the server has no
    /// endpoint API and therefore advertises no endpoints; every other
    /// failure is reported as a lookup failure.
    public static func lookup(using client: LumaBadgerAPIClient) async -> Outcome {
        do {
            return .advertised(try await client.serverEndpoints())
        } catch let error as APIError where error.isNotFound {
            return .noneAdvertised
        } catch {
            return .failed(error)
        }
    }
}

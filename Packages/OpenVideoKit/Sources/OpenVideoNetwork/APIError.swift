import Foundation

public enum APIError: Error, LocalizedError, Equatable, Sendable {
    case invalidBaseURL
    case invalidResponse
    case http(status: Int, message: String?)
    case decodingFailed(String)
    case transport(String)

    public var statusCode: Int? {
        guard case let .http(status, _) = self else { return nil }
        return status
    }

    public var isUnauthorized: Bool {
        statusCode == 401 || statusCode == 403
    }

    public var isUnsupportedMedia: Bool {
        statusCode == 415
    }

    public var isNotFound: Bool {
        statusCode == 404
    }

    public var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            return "The server address is not a valid URL."
        case .invalidResponse:
            return "The server returned an unexpected response."
        case let .http(status, message):
            if let message, !message.isEmpty {
                return message
            }
            if status == 401 || status == 403 {
                return "Pairing failed or the device token is no longer valid."
            }
            return "The server returned HTTP \(status)."
        case let .decodingFailed(detail):
            return "Could not read the server response: \(detail)"
        case let .transport(detail):
            return "Could not reach the server: \(detail)"
        }
    }
}

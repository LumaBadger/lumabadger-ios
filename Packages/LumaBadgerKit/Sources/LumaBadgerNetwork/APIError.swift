import Foundation

/// One entry in the `details` array of the server's error envelope.
public struct ValidationIssue: Codable, Hashable, Sendable {
    public var loc: [String]
    public var msg: String
    public var type: String

    private enum CodingKeys: String, CodingKey {
        case loc
        case msg
        case type
    }

    public init(loc: [String], msg: String, type: String) {
        self.loc = loc
        self.msg = msg
        self.type = type
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.msg = try container.decode(String.self, forKey: .msg)
        self.type = try container.decode(String.self, forKey: .type)

        var locContainer = try container.nestedUnkeyedContainer(forKey: .loc)
        var components: [String] = []
        while !locContainer.isAtEnd {
            if let string = try? locContainer.decode(String.self) {
                components.append(string)
            } else if let integer = try? locContainer.decode(Int.self) {
                components.append(String(integer))
            } else {
                throw DecodingError.dataCorruptedError(
                    in: locContainer,
                    debugDescription: "Unsupported location component."
                )
            }
        }
        self.loc = components
    }
}

/// The `error` member of the server's error envelope.
public struct APIErrorDetail: Codable, Hashable, Sendable {
    public var code: String
    public var message: String
    public var details: [ValidationIssue]?

    public init(code: String, message: String, details: [ValidationIssue]? = nil) {
        self.code = code
        self.message = message
        self.details = details
    }
}

/// The typed error envelope returned by the server for non-2xx responses.
public struct APIErrorResponse: Codable, Hashable, Sendable {
    public var error: APIErrorDetail

    public init(error: APIErrorDetail) {
        self.error = error
    }
}

public enum APIError: Error, LocalizedError, Equatable, Sendable {
    case invalidBaseURL
    case invalidResponse
    case http(status: Int, code: String?, message: String?, details: [ValidationIssue]?, retryAfter: TimeInterval?)
    case decodingFailed(String)
    case transport(String)
    case unsupportedServer(capabilityVersion: Int?)

    public var statusCode: Int? {
        guard case let .http(status, _, _, _, _) = self else { return nil }
        return status
    }

    public var code: String? {
        guard case let .http(_, code, _, _, _) = self else { return nil }
        return code
    }

    /// The server's `Retry-After` hint, in seconds, when one was supplied.
    public var retryAfter: TimeInterval? {
        guard case let .http(_, _, _, _, retryAfter) = self else { return nil }
        return retryAfter
    }

    /// The server's own message for the failure, when the error envelope
    /// carried one. Contract v11.5.1 uses it for actionable `403` responses
    /// that name the server binary which needs Full Disk Access.
    public var message: String? {
        guard case let .http(_, _, message, _, _) = self else { return nil }
        guard let message, !message.isEmpty else { return nil }
        return message
    }

    public var isUnauthorized: Bool {
        statusCode == 401
    }

    /// The server refused access to the resource. Contract v11.5.1 also uses
    /// `403` for an operating-system privacy denial, so this is not a pairing
    /// failure.
    public var isForbidden: Bool {
        statusCode == 403
    }

    public var isUnsupportedMedia: Bool {
        statusCode == 415
    }

    public var isNotFound: Bool {
        statusCode == 404
    }

    /// The server is older than the client can talk to.
    public var isUnsupportedServer: Bool {
        if case .unsupportedServer = self { return true }
        return false
    }

    public var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            return "The server address is not a valid URL."
        case .invalidResponse:
            return "The server returned an unexpected response."
        case let .http(status, _, message, _, _):
            if let message, !message.isEmpty {
                return message
            }
            if status == 401 {
                return "Pairing failed or the device token is no longer valid."
            }
            if status == 403 {
                return "The server denied access to this resource. The server owner may need to "
                    + "grant the server Full Disk Access on macOS."
            }
            return "The server returned HTTP \(status)."
        case let .decodingFailed(detail):
            return "Could not read the server response: \(detail)"
        case let .transport(detail):
            return "Could not reach the server: \(detail)"
        case let .unsupportedServer(capabilityVersion):
            if let capabilityVersion {
                return "This server reports capability version \(capabilityVersion), which this app cannot use. Update the server to continue."
            }
            return "This server did not report its capability version, which this app requires. Update the server to continue."
        }
    }
}

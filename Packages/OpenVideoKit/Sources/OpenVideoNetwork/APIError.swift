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

    public var isUnauthorized: Bool {
        statusCode == 401
    }

    public var isForbidden: Bool {
        statusCode == 403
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
        case let .http(status, _, message, _, _):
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

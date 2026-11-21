// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Any JSON value, for the params and results of bridge calls.
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int64)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Int64.self) { self = .int(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([JSONValue].self) { self = .array(value) }
        else { self = .object(try container.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}

extension JSONValue {
    public var stringValue: String? {
        if case .string(let value) = self { value } else { nil }
    }

    public var boolValue: Bool? {
        if case .bool(let value) = self { value } else { nil }
    }

    public var objectValue: [String: JSONValue]? {
        if case .object(let value) = self { value } else { nil }
    }

    public var arrayValue: [JSONValue]? {
        if case .array(let value) = self { value } else { nil }
    }

    /// A field of an object; nil for anything else.
    public subscript(key: String) -> JSONValue? {
        if case .object(let fields) = self { fields[key] } else { nil }
    }
}

/// One call from komado-mcp or komado-hook to the app (D-071).
public struct BridgeRequest: Codable, Equatable, Sendable {
    public let id: Int
    public let method: String
    public let params: JSONValue?

    public init(id: Int, method: String, params: JSONValue? = nil) {
        self.id = id
        self.method = method
        self.params = params
    }
}

public struct BridgeError: Codable, Equatable, Error, Sendable {
    public let code: String
    public let message: String

    public init(code: String, message: String) {
        self.code = code
        self.message = message
    }

    public static let unknownMethod = BridgeError(code: "unknown_method", message: "The app does not know this method")
    public static let badRequest = BridgeError(code: "bad_request", message: "The request is not valid JSON")
    public static let notAllowed = BridgeError(code: "not_allowed", message: "The app only answers its own komado-mcp and komado-hook")
    public static let mismatch = BridgeError(code: "mismatch", message: "The app answered a different request")
    public static let invalidParams = BridgeError(code: "invalid_params", message: "The request is missing a parameter or has one of the wrong type")
}

public struct BridgeResponse: Codable, Equatable, Sendable {
    public let id: Int
    public let result: JSONValue?
    public let error: BridgeError?

    public init(id: Int, result: JSONValue) {
        self.id = id
        self.result = result
        self.error = nil
    }

    public init(id: Int, error: BridgeError) {
        self.id = id
        self.result = nil
        self.error = error
    }
}

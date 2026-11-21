// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import MCP

extension JSONValue {
    /// A tool argument as the JSON the app's bridge carries.
    init(_ value: Value) {
        switch value {
        case .null: self = .null
        case .bool(let bool): self = .bool(bool)
        case .int(let int): self = .number(Double(int))
        case .double(let double): self = .number(double)
        case .string(let string): self = .string(string)
        case .data(_, let data): self = .string(data.base64EncodedString())
        case .array(let items): self = .array(items.map(JSONValue.init))
        case .object(let fields): self = .object(fields.mapValues(JSONValue.init))
        }
    }

    /// Paths of files named in a card, made absolute against komado-mcp's working directory,
    /// which is the Claude Code session's (D-073); the app runs elsewhere.
    func resolvingPaths(against directory: URL) -> JSONValue {
        switch self {
        case .object(let fields):
            if fields.count == 1, case .string(let path)? = fields["path"] {
                return .object(["path": .string(URL(fileURLWithPath: path, relativeTo: directory).standardizedFileURL.path)])
            }
            return .object(fields.mapValues { $0.resolvingPaths(against: directory) })
        case .array(let items):
            return .array(items.map { $0.resolvingPaths(against: directory) })
        default:
            return self
        }
    }
}

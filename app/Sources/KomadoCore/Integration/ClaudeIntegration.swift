// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Connecting Claude Code to komado in v0.1 (spec 7.7, 8.1, 8.4, D-023, D-075): the hooks go into
/// ~/.claude/settings.json and the MCP server is registered with `claude mcp add`. What will be
/// written is shown first; nothing else in the file changes.
public struct ClaudeIntegration: Sendable {
    public static let hookEvents = ["Stop", "UserPromptSubmit"]

    public let claudeDirectory: URL
    public let hookPath: String
    public let mcpPath: String

    public init(claudeDirectory: URL, hookPath: String, mcpPath: String) {
        self.claudeDirectory = claudeDirectory
        self.hookPath = hookPath
        self.mcpPath = mcpPath
    }

    public struct Failure: Error, Equatable {
        public let message: String
    }

    public var settingsFile: URL { claudeDirectory.appending(path: "settings.json") }
    public var backupFile: URL { claudeDirectory.appending(path: "settings.json.komado-backup") }

    /// The command that registers the MCP server (spec 8.1), as arguments to `claude`.
    public var mcpArguments: [String] { ["mcp", "add", "--scope", "user", "komado", "--", mcpPath] }

    /// The entry added under each hook event; its command marks it as komado's (D-075).
    public var hookEntry: JSONValue {
        .object(["hooks": .array([.object(["type": .string("command"), "command": .string(Self.shellQuoted(hookPath))])])])
    }

    /// The settings with komado's hook entries in place of any earlier ones.
    public func installing(into current: Data?) throws -> Data {
        var settings = try Self.object(current)
        var hooks = settings["hooks"].flatMap(Self.fields) ?? [:]
        for event in Self.hookEvents {
            hooks[event] = .array(Self.othersOnly(hooks[event]) + [hookEntry])
        }
        settings["hooks"] = .object(hooks)
        return try Self.encode(.object(settings))
    }

    /// The settings without komado's hook entries, for undoing the install.
    public func removing(from current: Data?) throws -> Data {
        var settings = try Self.object(current)
        guard var hooks = settings["hooks"].flatMap(Self.fields) else { return try Self.encode(.object(settings)) }
        for event in Self.hookEvents {
            let others = Self.othersOnly(hooks[event])
            hooks[event] = others.isEmpty ? nil : .array(others)
        }
        settings["hooks"] = hooks.isEmpty ? nil : .object(hooks)
        return try Self.encode(.object(settings))
    }

    public func isInstalled(in current: Data?) -> Bool {
        guard let settings = try? Self.object(current), let hooks = settings["hooks"].flatMap(Self.fields) else { return false }
        return Self.hookEvents.allSatisfy { event in
            guard case .array(let entries)? = hooks[event] else { return false }
            return entries.contains(hookEntry)
        }
    }

    /// Writes the hooks, keeping the previous file as a backup, then registers the MCP server.
    public func install(run: (_ arguments: [String]) throws -> Int32) throws {
        let files = FileManager.default
        let current = try? Data(contentsOf: settingsFile)
        let updated = try installing(into: current)
        try files.createDirectory(at: claudeDirectory, withIntermediateDirectories: true)
        // settings.json can hold secrets such as API keys in "env": the new file keeps the old
        // one's permissions, and a new file or the backup is readable by the user alone.
        let mode = (try? files.attributesOfItem(atPath: settingsFile.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0o600
        if let current {
            try current.write(to: backupFile, options: .atomic)
            try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backupFile.path)
        }
        try updated.write(to: settingsFile, options: .atomic)
        try files.setAttributes([.posixPermissions: mode], ofItemAtPath: settingsFile.path)
        guard try run(mcpArguments) == 0 else {
            throw Failure(message: "claude mcp add did not finish. Run: claude \(mcpArguments.joined(separator: " "))")
        }
    }

    static func object(_ data: Data?) throws -> [String: JSONValue] {
        guard let data, !data.isEmpty else { return [:] }
        guard case .object(let fields) = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            throw Failure(message: "settings.json is not a JSON object; fix it before connecting komado.")
        }
        return fields
    }

    static func fields(_ value: JSONValue) -> [String: JSONValue]? {
        if case .object(let fields) = value { fields } else { nil }
    }

    /// The entries of one event that are not komado's, so other tools' hooks stay as they are.
    static func othersOnly(_ value: JSONValue?) -> [JSONValue] {
        guard case .array(let entries)? = value else { return [] }
        return entries.filter { !isKomado($0) }
    }

    static func isKomado(_ entry: JSONValue) -> Bool {
        guard case .array(let hooks)? = entry["hooks"] else { return false }
        return !hooks.isEmpty && hooks.allSatisfy { $0["command"]?.stringValue?.contains("komado-hook") == true }
    }

    static func shellQuoted(_ path: String) -> String {
        path.contains(where: { $0 == " " || $0 == "'" }) ? "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" : path
    }

    static func encode(_ value: JSONValue) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }
}

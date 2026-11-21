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

    /// The entry as the window shows it, encoded the way it is written.
    public var hookEntryText: String {
        (try? String(decoding: Self.encode(hookEntry), as: UTF8.self)) ?? ""
    }

    /// The settings with komado's hook entries in place of any earlier ones.
    public func installing(into current: Data?) throws -> Data {
        var settings = try Self.object(current)
        var hooks = settings["hooks"]?.objectValue ?? [:]
        for event in Self.hookEvents {
            hooks[event] = .array(Self.othersOnly(hooks[event]) + [hookEntry])
        }
        settings["hooks"] = .object(hooks)
        return try Self.encode(.object(settings))
    }

    /// The settings without komado's hook entries, for undoing the install.
    public func removing(from current: Data?) throws -> Data {
        var settings = try Self.object(current)
        guard var hooks = settings["hooks"]?.objectValue else { return try Self.encode(.object(settings)) }
        for event in Self.hookEvents {
            let others = Self.othersOnly(hooks[event])
            hooks[event] = others.isEmpty ? nil : .array(others)
        }
        settings["hooks"] = hooks.isEmpty ? nil : .object(hooks)
        return try Self.encode(.object(settings))
    }

    public func isInstalled(in current: Data?) -> Bool {
        guard let settings = try? Self.object(current), let hooks = settings["hooks"]?.objectValue else { return false }
        return Self.hookEvents.allSatisfy { hooks[$0]?.arrayValue?.contains(hookEntry) == true }
    }

    /// Writes the hooks, keeping the previous file as a backup.
    public func writeSettings() throws {
        let files = FileManager.default
        let current = try? Data(contentsOf: settingsFile)
        let updated = try installing(into: current)
        try files.createDirectory(at: claudeDirectory, withIntermediateDirectories: true)
        // settings.json can hold secrets such as API keys in "env": the new file keeps the old
        // one's permissions, and a new file or the backup is readable by the user alone.
        let mode = (try? files.attributesOfItem(atPath: settingsFile.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0o600
        if let current { try Self.write(current, to: backupFile, mode: 0o600) }
        try Self.write(updated, to: settingsFile, mode: mode)
    }

    /// Registers the MCP server with Claude Code's own command.
    public func registerMCP(run: (_ arguments: [String]) throws -> Int32) throws {
        guard try run(mcpArguments) == 0 else {
            throw Failure(message: "claude mcp add did not finish. Run: claude \(mcpArguments.joined(separator: " "))")
        }
    }

    public func install(run: (_ arguments: [String]) throws -> Int32) throws {
        try writeSettings()
        try registerMCP(run: run)
    }

    /// Claude Code's usual install locations; an app started from Finder does not get the shell's PATH.
    public static func claudeExecutable(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        let candidates = [
            home.appending(path: ".local/bin/claude"), home.appending(path: ".claude/local/claude"),
            URL(fileURLWithPath: "/opt/homebrew/bin/claude"), URL(fileURLWithPath: "/usr/local/bin/claude"),
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// Runs a command and waits for it; call it off the main thread.
    public static func run(_ executable: URL, _ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    /// Written to a file created with `mode` and moved into place, so it is never readable by others.
    static func write(_ data: Data, to url: URL, mode: Int) throws {
        let temporary = url.deletingLastPathComponent().appending(path: ".\(url.lastPathComponent).komado-\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: mode]) else {
            throw Failure(message: "\(url.path) could not be written.")
        }
        guard rename(temporary.path, url.path) == 0 else {
            try? FileManager.default.removeItem(at: temporary)
            throw Failure(message: "\(url.path) could not be written.")
        }
    }

    static func object(_ data: Data?) throws -> [String: JSONValue] {
        guard let data, !data.isEmpty else { return [:] }
        guard case .object(let fields) = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            throw Failure(message: "settings.json is not a JSON object; fix it before connecting komado.")
        }
        return fields
    }

    /// The entries of one event that are not komado's, so other tools' hooks stay as they are.
    static func othersOnly(_ value: JSONValue?) -> [JSONValue] {
        (value?.arrayValue ?? []).filter { !isKomado($0) }
    }

    static func isKomado(_ entry: JSONValue) -> Bool {
        guard let hooks = entry["hooks"]?.arrayValue else { return false }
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

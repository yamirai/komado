// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Connecting Claude Code to komado in v0.1 (spec 7.7, 8.1, 8.4, D-023, D-075): the hooks go into
/// ~/.claude/settings.json and the MCP server is registered with `claude mcp add`. What will be
/// written is shown first; every other setting keeps its value.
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
    /// Removing an earlier registration first lets a moved app register its new path.
    var mcpRemoveArguments: [String] { ["mcp", "remove", "--scope", "user", "komado"] }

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
        var hooks = try Self.hooks(in: settings)
        for event in Self.hookEvents {
            hooks[event] = .array(try Self.withoutKomado(hooks[event]) + [hookEntry])
        }
        settings["hooks"] = .object(hooks)
        return try Self.encode(.object(settings))
    }

    /// The settings without komado's hook entries, for undoing the install.
    public func removing(from current: Data?) throws -> Data {
        var settings = try Self.object(current)
        var hooks = try Self.hooks(in: settings)
        for event in Self.hookEvents {
            let others = try Self.withoutKomado(hooks[event])
            hooks[event] = others.isEmpty ? nil : .array(others)
        }
        settings["hooks"] = hooks.isEmpty ? nil : .object(hooks)
        return try Self.encode(.object(settings))
    }

    public func isInstalled(in current: Data?) -> Bool {
        guard let settings = try? Self.object(current), let hooks = settings["hooks"]?.objectValue else { return false }
        return Self.hookEvents.allSatisfy { hooks[$0]?.arrayValue?.contains(hookEntry) == true }
    }

    /// The file written, following a symbolic link so a link kept in a dotfiles repository stays.
    var target: URL { settingsFile.resolvingSymlinksInPath() }

    /// Writes the hooks. The file as it was before komado first touched it is kept as a backup.
    public func writeSettings() throws {
        let current = try Self.readExisting(target, shownAs: settingsFile)
        let updated = try installing(into: current)
        if let current, !FileManager.default.fileExists(atPath: backupFile.path) {
            try Self.write(current, to: backupFile, mode: 0o600)
        }
        try Self.replace(target, with: updated, newMode: 0o600)
    }

    /// A file of the user's that komado edits, as it is now: nil when there is none. One that exists
    /// but cannot be read is never treated as empty and overwritten.
    static func readExisting(_ url: URL, shownAs shown: URL) throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let data = try? Data(contentsOf: url) else {
            throw Failure(message: String(localized: "\(shown.path) could not be read, so it was left as it is."))
        }
        return data
    }

    /// Writes a file of the user's in place. It keeps its permissions but never more open than 0644,
    /// since settings.json can hold secrets such as API keys in "env"; a new file gets `newMode`.
    static func replace(_ url: URL, with data: Data, newMode: Int) throws {
        let files = FileManager.default
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let existing = (try? files.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue
        try write(data, to: url, mode: (existing ?? newMode) & 0o644)
    }

    /// Registers the MCP server with Claude Code's own command, replacing an earlier registration.
    public func registerMCP(run: (_ arguments: [String]) throws -> (status: Int32, output: String)) throws {
        _ = try? run(mcpRemoveArguments)
        let result = try run(mcpArguments)
        guard result.status == 0 else {
            let command = (["claude"] + mcpArguments).joined(separator: " ")
            throw Failure(message: String(localized: "claude mcp add did not finish (\(result.output)). Run it in a terminal: \(command)"))
        }
    }

    public func install(run: (_ arguments: [String]) throws -> (status: Int32, output: String)) throws {
        try writeSettings()
        try registerMCP(run: run)
    }

    /// Where the user's login shell finds `claude` (spec 7.6), once `locateClaude` has run; an app
    /// started from Finder does not get the shell's PATH.
    nonisolated(unsafe) private static var located: URL?
    private static let locatedLock = NSLock()

    /// Asks the user's login shell where `claude` is and remembers it; call it off the main thread.
    public static func locateClaude() {
        let found = findClaude(shell: ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh")
        locatedLock.withLock { located = found }
    }

    /// Where an interactive login shell finds `claude`, if it does; interactive, so PATH set in
    /// .zshrc or .bashrc counts too.
    public static func findClaude(shell: String) -> URL? {
        (try? run(URL(fileURLWithPath: shell), ["-l", "-i", "-c", "command -v claude"], timeout: 5))
            .flatMap { $0.status == 0 ? executablePath(inShellOutput: $0.output) : nil }
    }

    /// The last line a login shell printed, when it is an executable's absolute path; startup files
    /// may print other lines first.
    static func executablePath(inShellOutput output: String) -> URL? {
        guard let line = output.split(whereSeparator: \.isNewline).last.map(String.init), line.hasPrefix("/"),
            FileManager.default.isExecutableFile(atPath: line)
        else { return nil }
        return URL(fileURLWithPath: line)
    }

    /// `claude` as the login shell found it, or else in Claude Code's usual install locations.
    public static func claudeExecutable(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        if let located = locatedLock.withLock({ located }), FileManager.default.isExecutableFile(atPath: located.path) {
            return located
        }
        let candidates = [
            home.appending(path: ".local/bin/claude"), home.appending(path: ".claude/local/claude"),
            URL(fileURLWithPath: "/opt/homebrew/bin/claude"), URL(fileURLWithPath: "/usr/local/bin/claude"),
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// Runs a command and waits for it, keeping what it printed; call it off the main thread. One
    /// still running after `timeout` seconds is stopped.
    public static func run(
        _ executable: URL,
        _ arguments: [String],
        in directory: URL? = nil,
        timeout: TimeInterval = 60
    ) throws -> (status: Int32, output: String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let stop = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stop)
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        stop.cancel()
        return (process.terminationStatus, String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Written to a file created with `mode` and moved into place, so it is never readable by others.
    static func write(_ data: Data, to url: URL, mode: Int) throws {
        let temporary = url.deletingLastPathComponent().appending(path: ".\(url.lastPathComponent).komado-\(UUID().uuidString)")
        let failed = Failure(message: String(localized: "\(url.path) could not be written."))
        // Created with its mode before any byte is written, so the content is never readable by others.
        let fd = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL, mode_t(mode))
        guard fd >= 0 else { throw failed }
        let written = data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let count = Foundation.write(fd, buffer.baseAddress! + offset, buffer.count - offset)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return false }
                offset += count
            }
            return fsync(fd) == 0
        }
        close(fd)
        guard written, rename(temporary.path, url.path) == 0 else {
            unlink(temporary.path)
            throw failed
        }
    }

    static func object(_ data: Data?) throws -> [String: JSONValue] {
        guard let data, !data.isEmpty else { return [:] }
        guard let fields = (try? JSONDecoder().decode(JSONValue.self, from: data))?.objectValue else {
            throw Failure(message: String(localized: "settings.json is not a JSON object; fix it before connecting komado."))
        }
        return fields
    }

    /// The "hooks" object; a value of another shape is the user's to fix, never overwritten.
    static func hooks(in settings: [String: JSONValue]) throws -> [String: JSONValue] {
        guard let value = settings["hooks"] else { return [:] }
        guard let hooks = value.objectValue else { throw unexpectedHooks }
        return hooks
    }

    static let unexpectedHooks = Failure(message: String(localized: "The hooks in settings.json are not in the expected form; fix them before connecting komado."))

    /// One event's entries without komado's commands; an entry left with no commands goes.
    static func withoutKomado(_ value: JSONValue?) throws -> [JSONValue] {
        guard let value else { return [] }
        guard let entries = value.arrayValue else { throw unexpectedHooks }
        return entries.compactMap { entry in
            guard var fields = entry.objectValue, let hooks = fields["hooks"]?.arrayValue else { return entry }
            let kept = hooks.filter { !isKomado(command: $0["command"]?.stringValue) }
            if kept.count == hooks.count { return entry }
            guard !kept.isEmpty else { return nil }
            fields["hooks"] = .array(kept)
            return .object(fields)
        }
    }

    /// A command running an executable named komado-hook, wherever the app was.
    static func isKomado(command: String?) -> Bool {
        guard let command else { return false }
        let path = command.hasPrefix("'") && command.hasSuffix("'") && command.count > 1
            ? String(command.dropFirst().dropLast()).replacingOccurrences(of: "'\\''", with: "'")
            : command
        return URL(fileURLWithPath: path).lastPathComponent == "komado-hook"
    }

    /// Always quoted: Claude Code runs the command through a shell, and an app path can hold
    /// any character.
    static func shellQuoted(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func encode(_ value: JSONValue) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }
}

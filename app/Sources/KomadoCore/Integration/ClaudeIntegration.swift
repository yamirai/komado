// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Connecting Claude Code to komado (spec 7.7, 8.1, 8.3, D-092): the skill, the MCP server and the
/// hooks come as one plugin from the marketplace folder inside the app, installed with Claude
/// Code's own commands. Claude Code reads a plugin from a local folder in place, so updating the
/// app updates the plugin. The guidance in CLAUDE.md is written separately (ClaudeGuidance).
public struct ClaudeIntegration: Sendable {
    public static let marketplace = "komado"
    public static let plugin = "komado@komado"
    public static let listArguments = ["plugin", "list", "--json"]

    public let claudeDirectory: URL
    /// The marketplace folder inside the app, `Contents/Resources/ClaudePlugins`.
    public let marketplacePath: String

    public init(claudeDirectory: URL, marketplacePath: String) {
        self.claudeDirectory = claudeDirectory
        self.marketplacePath = marketplacePath
    }

    public struct Failure: Error, Equatable {
        public let message: String
    }

    /// The plugin's folder; its MCP server and hooks run the executables in `Contents/MacOS`.
    public var pluginPath: String { marketplacePath + "/plugins/komado" }

    /// The commands that install the plugin, as arguments to `claude`.
    public var installCommands: [[String]] {
        [
            ["plugin", "marketplace", "add", "--scope", "user", marketplacePath],
            ["plugin", "install", "--scope", "user", Self.plugin],
        ]
    }

    public var uninstallCommands: [[String]] {
        [["plugin", "uninstall", "--scope", "user", Self.plugin], ["plugin", "marketplace", "remove", Self.marketplace]]
    }

    /// Commands as the user would type them in a terminal, one per line.
    public static func display(_ commands: [[String]]) -> String {
        commands.map { (["claude"] + $0).map(quotedIfNeeded).joined(separator: " ") }.joined(separator: "\n")
    }

    private static func quotedIfNeeded(_ argument: String) -> String {
        argument.contains(where: { $0 == " " || $0 == "'" || $0 == "\"" })
            ? "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
            : argument
    }

    public enum PluginState: Equatable, Sendable {
        case absent
        case installed
        /// Installed but turned off in Claude Code.
        case disabled
        /// Installed from another copy of the app, which may since have moved or gone.
        case elsewhere
    }

    private struct ListedPlugin: Decodable {
        let id: String
        let enabled: Bool?
        let readFromFolder: String?
    }

    /// The plugin's state in the output of `claude plugin list --json`; nil when it cannot be read.
    public func pluginState(inList output: String) -> PluginState? {
        // Anything Claude Code prints before the JSON array is not part of it.
        guard let start = output.firstIndex(of: "["),
            let listed = try? JSONDecoder().decode([ListedPlugin].self, from: Data(output[start...].utf8))
        else { return nil }
        guard let entry = listed.first(where: { $0.id == Self.plugin }) else { return .absent }
        if let folder = entry.readFromFolder, Self.canonical(folder) != Self.canonical(pluginPath) { return .elsewhere }
        return entry.enabled == false ? .disabled : .installed
    }

    private static func canonical(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// Installs the plugin from this copy of the app and checks that Claude Code lists it.
    public func installPlugin(run: (_ arguments: [String]) throws -> (status: Int32, output: String)) throws {
        // A marketplace added from another copy of the app keeps its folder; it is added again from here.
        _ = try? run(["plugin", "marketplace", "remove", Self.marketplace])
        for arguments in installCommands {
            let result = try run(arguments)
            guard result.status == 0 else {
                throw Failure(message: String(localized: "Claude Code did not install the komado plugin (\(result.output)). Run these in a terminal:\n\(Self.display(installCommands))"))
            }
        }
        guard try listedState(run: run) == .installed else {
            throw Failure(message: String(localized: "Claude Code does not list the komado plugin as installed. Run these in a terminal:\n\(Self.display(installCommands))"))
        }
    }

    /// Removes the plugin and its marketplace; a part already gone, for example by hand, is what
    /// the user asked for, so only the plugin still listed counts as a failure.
    public func uninstallPlugin(run: (_ arguments: [String]) throws -> (status: Int32, output: String)) throws {
        let outputs = uninstallCommands.map { (try? run($0))?.output ?? "" }
        guard try listedState(run: run) == .absent else {
            throw Failure(message: String(localized: "Claude Code still lists the komado plugin (\(outputs.joined(separator: " ")))."))
        }
    }

    private func listedState(run: (_ arguments: [String]) throws -> (status: Int32, output: String)) throws -> PluginState? {
        let result = try run(Self.listArguments)
        return result.status == 0 ? pluginState(inList: result.output) : nil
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
    /// so a file the user kept private stays private; a new file gets `newMode`.
    static func replace(_ url: URL, with data: Data, newMode: Int) throws {
        let files = FileManager.default
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let existing = (try? files.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue
        try write(data, to: url, mode: (existing ?? newMode) & 0o644)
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
}

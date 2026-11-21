// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore

/// The v0.1 Claude Code connection (D-023, D-075): shown once after the first sign-in, and from
/// the menu at any time.
@MainActor
@Observable
final class IntegrationModel {
    let integration: ClaudeIntegration
    private(set) var isInstalled = false
    private(set) var message: String?
    /// Asks the menu bar to open the window; changed once after the first sign-in.
    private(set) var offerRequest = 0
    private static let offeredKey = "claudeIntegrationOffered"

    init() {
        let tools = Bundle.main.bundleURL.appending(path: "Contents/MacOS")
        integration = ClaudeIntegration(
            claudeDirectory: FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude"),
            hookPath: tools.appending(path: "komado-hook").path,
            mcpPath: tools.appending(path: "komado-mcp").path
        )
        refresh()
    }

    func refresh() {
        isInstalled = integration.isInstalled(in: try? Data(contentsOf: integration.settingsFile))
    }

    /// Offers the connection the first time someone is signed in on this Mac.
    func offerOnce() {
        guard !UserDefaults.standard.bool(forKey: Self.offeredKey), !isInstalled else { return }
        UserDefaults.standard.set(true, forKey: Self.offeredKey)
        offerRequest += 1
    }

    /// What the window shows before anything is written.
    var preview: String {
        let entry = (try? String(decoding: JSONEncoder.pretty.encode(integration.hookEntry), as: UTF8.self)) ?? ""
        return entry
    }

    var command: String { (["claude"] + integration.mcpArguments).joined(separator: " ") }

    func install() {
        message = nil
        do {
            guard let claude = Self.claudeExecutable() else {
                // The hooks still help; the MCP server needs the command run by hand.
                _ = try integration.installing(into: try? Data(contentsOf: integration.settingsFile))
                try integration.install { _ in 0 }
                message = String(localized: "The hooks are installed. Claude Code was not found, so run this in a terminal: \(command)")
                refresh()
                return
            }
            try integration.install { arguments in
                let process = Process()
                process.executableURL = claude
                process.arguments = arguments
                try process.run()
                process.waitUntilExit()
                return process.terminationStatus
            }
            refresh()
        } catch let failure as ClaudeIntegration.Failure {
            message = failure.message
        } catch {
            message = String(localized: "~/.claude/settings.json could not be written.")
        }
    }

    /// Claude Code's usual install locations; an app started from Finder does not get the shell's PATH.
    static func claudeExecutable() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [
            home.appending(path: ".local/bin/claude"), home.appending(path: ".claude/local/claude"),
            URL(fileURLWithPath: "/opt/homebrew/bin/claude"), URL(fileURLWithPath: "/usr/local/bin/claude"),
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}

private extension JSONEncoder {
    static var pretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}

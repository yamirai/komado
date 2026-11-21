// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore

/// The v0.1 Claude Code connection (D-023, D-075): shown once after the first sign-in, and from
/// the menu at any time.
@MainActor
@Observable
final class IntegrationModel {
    private let integration: ClaudeIntegration
    private(set) var isInstalled = false
    private(set) var isInstalling = false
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

    var settingsPath: String { integration.settingsFile.path }
    var preview: String { integration.hookEntryText }
    var command: String { (["claude"] + integration.mcpArguments).joined(separator: " ") }

    func refresh() {
        isInstalled = integration.isInstalled(in: try? Data(contentsOf: integration.settingsFile))
    }

    /// Offers the connection the first time someone is signed in on this Mac.
    func offerOnce() {
        guard !UserDefaults.standard.bool(forKey: Self.offeredKey), !isInstalled else { return }
        UserDefaults.standard.set(true, forKey: Self.offeredKey)
        offerRequest += 1
    }

    func install() async {
        message = nil
        isInstalling = true
        defer { isInstalling = false }
        let integration = integration
        let claude = ClaudeIntegration.claudeExecutable()
        do {
            // Writing files and waiting for claude mcp add happen off the main thread.
            try await Task.detached {
                try integration.writeSettings()
                if let claude { try integration.registerMCP { try ClaudeIntegration.run(claude, $0) } }
            }.value
            if claude == nil {
                // The hooks still help; the MCP server needs the command run by hand.
                message = String(localized: "The hooks are installed. Claude Code was not found, so run this in a terminal: \(command)")
            }
        } catch let failure as ClaudeIntegration.Failure {
            message = failure.message
        } catch {
            message = String(localized: "~/.claude/settings.json could not be written.")
        }
        refresh()
    }
}

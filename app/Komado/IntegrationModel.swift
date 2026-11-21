// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore

/// The v0.1 Claude Code connection (D-023, D-075): shown once after the first sign-in, and from
/// the menu at any time.
@MainActor
@Observable
final class IntegrationModel {
    private let integration: ClaudeIntegration
    /// Hooks in place and the MCP server registered.
    private(set) var isInstalled = false
    private(set) var isInstalling = false
    private(set) var message: String?
    /// Asks the menu bar to open the window; changed once after the first sign-in.
    private(set) var offerRequest = 0
    private static let offeredKey = "claudeIntegrationOffered"
    /// Set while the hooks are written but the MCP server is not yet registered.
    private static let registrationPendingKey = "claudeMCPRegistrationPending"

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
            && !UserDefaults.standard.bool(forKey: Self.registrationPendingKey)
    }

    /// Offers the connection the first time someone is signed in on this Mac.
    func offerOnce() {
        guard !UserDefaults.standard.bool(forKey: Self.offeredKey), !isInstalled else { return }
        offerRequest += 1
    }

    /// The window was shown, so the offer is not made again.
    func markOffered() {
        UserDefaults.standard.set(true, forKey: Self.offeredKey)
    }

    /// Why the app's own path is not one to write into the user's settings, if it is not.
    var unsuitableLocation: String? {
        let bundle = Bundle.main.bundleURL.path
        let tools = [integration.hookPath, integration.mcpPath]
        if bundle.hasPrefix("/Volumes/") || bundle.contains("/AppTranslocation/") || bundle.contains("/DerivedData/") {
            return String(localized: "Move komado to the Applications folder and open it from there before connecting Claude Code.")
        }
        if !tools.allSatisfy({ FileManager.default.isExecutableFile(atPath: $0) }) {
            return String(localized: "This copy of komado is missing its Claude Code tools. Install komado again.")
        }
        return nil
    }

    func install() async {
        message = nil
        if let reason = unsuitableLocation {
            message = reason
            return
        }
        isInstalling = true
        defer { isInstalling = false }
        let integration = integration
        let claude = ClaudeIntegration.claudeExecutable()
        do {
            // Writing files and waiting for claude mcp add happen off the main thread.
            try await Task.detached { try integration.writeSettings() }.value
            UserDefaults.standard.set(true, forKey: Self.registrationPendingKey)
            guard let claude else {
                // The hooks still help; the MCP server needs the command run by hand.
                message = String(localized: "The hooks are installed. Claude Code was not found, so run this in a terminal: \(command)")
                refresh()
                return
            }
            try await Task.detached { try integration.registerMCP { try ClaudeIntegration.run(claude, $0) } }.value
            UserDefaults.standard.set(false, forKey: Self.registrationPendingKey)
        } catch let failure as ClaudeIntegration.Failure {
            message = failure.message
        } catch {
            message = String(localized: "Claude Code could not be run. Run this in a terminal: \(command)")
        }
        refresh()
    }
}

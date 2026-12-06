// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore

/// The Claude Code connection (spec 7.7, D-092): shown once after the first sign-in, and from the
/// menu at any time.
@MainActor
@Observable
final class IntegrationModel {
    private let integration: ClaudeIntegration
    /// The komado plugin is in place.
    private(set) var isInstalled = false
    private(set) var message: String?
    /// Asks the menu bar to open the window; changed once after the first sign-in.
    private(set) var offerRequest = 0
    private static let offeredKey = "claudeIntegrationOffered"
    /// Whether the user turned the plugin on, which the check expects to stay in place.
    private static let wantedKey = "claudeIntegrationWanted"
    /// What the last check found wrong, in the user's words.
    private(set) var problems: [String] = []
    /// `claude --version` as last read; nil when Claude Code was not found.
    private var claudeVersionOutput: String?
    /// The plugin as `claude plugin list` last showed it; nil before asking or when it could not be asked.
    private var pluginState: ClaudeIntegration.PluginState?
    /// Set while the plugin is being turned on or off.
    private(set) var isChanging = false
    /// komado-mcp and komado-hook, which the plugin runs from inside this app.
    private let tools = Bundle.main.bundleURL.appending(path: "Contents/MacOS")

    init() {
        integration = ClaudeIntegration(marketplacePath: Bundle.main.bundleURL.appending(path: "Contents/Resources/ClaudePlugins").path)
        refresh()
    }

    /// Reads the plugin's state and what is wrong with it if the user turned it on.
    func refresh() {
        // Until Claude Code has been asked, the plugin is shown as the user last left it.
        isInstalled = pluginState.map { $0 == .installed } ?? Self.wanted
        problems = IntegrationHealth.problems(
            pluginWanted: Self.wanted,
            pluginState: pluginState,
            claudeVersionOutput: claudeVersionOutput,
            hooksNotRunning: IntegrationSignals.hooksNotRunning()
        ).map(IntegrationHealth.describe)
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

    /// Why this copy of the app is not one for Claude Code to run the plugin from, if it is not.
    var unsuitableLocation: String? {
        let bundle = Bundle.main.bundleURL.path
        if bundle.hasPrefix("/Volumes/") || bundle.contains("/AppTranslocation/") || bundle.contains("/DerivedData/") {
            return String(localized: "Move komado to the Applications folder and open it from there before connecting Claude Code.")
        }
        let parts = [tools.appending(path: "komado-hook").path, tools.appending(path: "komado-mcp").path]
        guard parts.allSatisfy(FileManager.default.isExecutableFile(atPath:)),
            FileManager.default.fileExists(atPath: integration.pluginPath)
        else {
            return String(localized: "This copy of komado is missing its Claude Code tools. Install komado again.")
        }
        return nil
    }

    func preview(turningOn: Bool) -> String {
        integration.preview(turningOn: turningOn)
    }

    /// Turns the plugin on or off after the user has seen what is run.
    func set(on: Bool) async {
        isChanging = true
        defer { isChanging = false }
        message = nil
        if on, let reason = unsuitableLocation {
            message = reason
            return
        }
        do {
            try await setPlugin(on: on)
        } catch let failure as ClaudeIntegration.Failure {
            message = failure.message
        } catch {
            message = String(localized: "Claude Code could not be run. Run these in a terminal:\n\(preview(turningOn: on))")
        }
        refresh()
    }

    /// Installs or removes the plugin with Claude Code's own commands, off the main thread.
    private func setPlugin(on: Bool) async throws {
        guard let claude = ClaudeIntegration.claudeExecutable() else {
            message = String(localized: "Claude Code was not found. Run these in a terminal:\n\(preview(turningOn: on))")
            return
        }
        let integration = integration
        try await Task.detached {
            let run = { (arguments: [String]) in try ClaudeIntegration.run(claude, arguments) }
            if on { try integration.installPlugin(run: run) } else { try integration.uninstallPlugin(run: run) }
        }.value
        pluginState = on ? .installed : .absent
        // The plugin brings the hooks, so turning it on starts the check that they run.
        if on != Self.wanted { IntegrationSignals.recordHooks(on: on, at: Date()) }
        UserDefaults.standard.set(on ? ["plugin"] : [], forKey: Self.wantedKey)
    }

    /// Stored as the list `["plugin"]`, the shape already saved on Macs that connected before.
    private static var wanted: Bool {
        UserDefaults.standard.stringArray(forKey: wantedKey)?.contains("plugin") == true
    }

    /// Checks the plugin the user turned on and Claude Code's version every hour (spec 7.7); runs
    /// for the app's lifetime.
    func watch() async {
        while !Task.isCancelled {
            await askClaudeCode()
            refresh()
            try? await Task.sleep(for: .seconds(3600))
        }
    }

    /// Claude Code's version and the plugin's state, from Claude Code's own commands.
    private func askClaudeCode() async {
        // Looked up again each time, so a Claude Code installed or moved since is found.
        await Task.detached { ClaudeIntegration.locateClaude() }.value
        guard let claude = ClaudeIntegration.claudeExecutable() else {
            (claudeVersionOutput, pluginState) = (nil, nil)
            return
        }
        let integration = integration
        let (version, state) = await Task.detached {
            let version = try? ClaudeIntegration.run(claude, ["--version"], timeout: 10)
            let listed = try? ClaudeIntegration.run(claude, ClaudeIntegration.listArguments, timeout: 30)
            return (
                version.flatMap { $0.status == 0 ? $0.output : nil },
                listed.flatMap { $0.status == 0 ? integration.pluginState(inList: $0.output) : nil }
            )
        }.value
        (claudeVersionOutput, pluginState) = (version, state)
    }
}

// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore

/// The Claude Code connection (spec 7.7, D-092): shown once after the first sign-in, and from the
/// menu at any time.
@MainActor
@Observable
final class IntegrationModel {
    private let integration: ClaudeIntegration
    /// Every part that connecting turns on is in place.
    private(set) var isInstalled = false
    private(set) var isInstalling = false
    private(set) var message: String?
    /// Asks the menu bar to open the window; changed once after the first sign-in.
    private(set) var offerRequest = 0
    private static let offeredKey = "claudeIntegrationOffered"
    /// Set once komado installed its plugin, cleared when it removed it; the state shown until
    /// Claude Code has been asked.
    private static let pluginInstalledKey = "claudePluginInstalled"
    /// Each item's state as last read (spec 7.7).
    private(set) var states: [IntegrationItem: Bool] = [:]
    /// The parts the user turned on, which the check expects to stay in place.
    private static let wantedKey = "claudeIntegrationWanted"
    /// What the last check found wrong, in the user's words.
    private(set) var problems: [String] = []
    /// `claude --version` as last read; nil when Claude Code was not found.
    private var claudeVersionOutput: String?
    /// The plugin as `claude plugin list` last showed it; nil before asking or when it could not be asked.
    private var pluginState: ClaudeIntegration.PluginState?
    /// Set while a part is being turned on or off.
    private(set) var isChanging = false
    /// komado-mcp and komado-hook, which the plugin runs from inside this app.
    private let tools = Bundle.main.bundleURL.appending(path: "Contents/MacOS")

    init() {
        integration = ClaudeIntegration(
            claudeDirectory: FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude"),
            marketplacePath: Bundle.main.bundleURL.appending(path: "Contents/Resources/ClaudePlugins").path
        )
        refresh()
    }

    /// What connecting turns on: the plugin, or exactly the parts the organization's profile lists
    /// (D-093).
    let connectParts: Set<IntegrationItem> = ManagedSettings.current.integration ?? [.plugin]
    /// Whether the organization's profile chose the parts.
    var partsAreManaged: Bool { ManagedSettings.current.integration != nil }
    /// The CLAUDE.md guidance, when connecting turns it on too.
    var extraParts: [IntegrationItem] { connectParts.contains(.guidance) ? [.guidance] : [] }
    var command: String { ClaudeIntegration.display(integration.installCommands) }

    /// Reads each part's state and what is wrong with the parts the user turned on.
    func refresh() {
        let installed = pluginState.map { $0 == .installed } ?? UserDefaults.standard.bool(forKey: Self.pluginInstalledKey)
        states = integration.states(pluginInstalled: installed)
        isInstalled = !connectParts.isEmpty && connectParts.allSatisfy { states[$0] == true }
        problems = IntegrationHealth.problems(
            wanted: Self.wanted,
            states: states,
            pluginState: pluginState,
            integration: integration,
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

    func install() async {
        message = nil
        if let reason = unsuitableLocation {
            message = reason
            return
        }
        isInstalling = true
        defer { isInstalling = false }
        do {
            if connectParts.contains(.guidance) {
                let integration = integration
                try await Task.detached { try integration.setGuidance(on: true) }.value
                want([.guidance], on: true)
            }
            if connectParts.contains(.plugin) {
                try await setPlugin(on: true)
            }
        } catch let failure as ClaudeIntegration.Failure {
            message = failure.message
        } catch {
            message = String(localized: "Claude Code could not be run. Run these in a terminal:\n\(command)")
        }
        refresh()
    }

    func preview(_ item: IntegrationItem, turningOn: Bool) -> (place: String, content: String) {
        integration.preview(item, turningOn: turningOn)
    }

    /// Turns one item on or off after the user has seen the preview.
    func set(_ item: IntegrationItem, on: Bool) async {
        isChanging = true
        defer { isChanging = false }
        message = nil
        if on, let reason = unsuitableLocation {
            message = reason
            return
        }
        do {
            switch item {
            case .plugin:
                try await setPlugin(on: on)
            case .guidance:
                let integration = integration
                try await Task.detached { try integration.setGuidance(on: on) }.value
                want([.guidance], on: on)
            }
        } catch let failure as ClaudeIntegration.Failure {
            message = failure.message
        } catch {
            message = String(localized: "The change could not be written. Try again.")
        }
        refresh()
    }

    /// Installs or removes the plugin with Claude Code's own commands, off the main thread.
    private func setPlugin(on: Bool) async throws {
        guard let claude = ClaudeIntegration.claudeExecutable() else {
            message = String(localized: "Claude Code was not found. Run these in a terminal:\n\(preview(.plugin, turningOn: on).content)")
            return
        }
        let integration = integration
        try await Task.detached {
            let run = { (arguments: [String]) in try ClaudeIntegration.run(claude, arguments) }
            if on { try integration.installPlugin(run: run) } else { try integration.uninstallPlugin(run: run) }
        }.value
        UserDefaults.standard.set(on, forKey: Self.pluginInstalledKey)
        pluginState = on ? .installed : .absent
        want([.plugin], on: on)
    }

    private func want(_ items: Set<IntegrationItem>, on: Bool) {
        var wanted = Self.wanted
        // The plugin brings the hooks, so turning it on starts the check that they run.
        if items.contains(.plugin), on != wanted.contains(.plugin) { IntegrationSignals.recordHooks(on: on, at: Date()) }
        if on { wanted.formUnion(items) } else { wanted.subtract(items) }
        UserDefaults.standard.set(wanted.map(\.rawValue).sorted(), forKey: Self.wantedKey)
    }

    private static var wanted: Set<IntegrationItem> {
        Set((UserDefaults.standard.stringArray(forKey: wantedKey) ?? []).compactMap(IntegrationItem.init(rawValue:)))
    }

    /// Checks the parts the user turned on and Claude Code's version every hour (spec 7.7); runs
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

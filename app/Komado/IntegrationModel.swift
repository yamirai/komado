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
    /// Set once komado registered its MCP server, cleared when it removed it.
    private static let registeredKey = "claudeMCPRegistered"
    /// Each item's state as last read (spec 7.7).
    private(set) var states: [IntegrationItem: Bool] = [:]
    /// The parts the user turned on, which the check expects to stay in place.
    private static let wantedKey = "claudeIntegrationWanted"
    /// What the last check found wrong, in the user's words.
    private(set) var problems: [String] = []
    /// `claude --version` as last read; nil when Claude Code was not found.
    private var claudeVersionOutput: String?
    /// Whether Claude Code lists komado's MCP server, as last asked; nil before asking.
    private var mcpListed: Bool?
    /// Set while a part is being turned on or off.
    private(set) var isChanging = false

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
    /// What connecting turns on: the hooks and the MCP server, or exactly the parts the
    /// organization's profile lists (D-083), for example when it distributes the hooks itself.
    let connectParts: Set<IntegrationItem> = ManagedSettings.current.integration ?? [.hooks, .mcp]
    /// Whether the organization's profile chose the parts.
    var partsAreManaged: Bool { ManagedSettings.current.integration != nil }
    /// The skill and the CLAUDE.md guidance, when connecting turns them on too.
    var extraParts: [IntegrationItem] { [IntegrationItem.skill, .guidance].filter(connectParts.contains) }
    var preview: String { integration.hookEntryText }
    var command: String { (["claude"] + integration.mcpArguments).joined(separator: " ") }

    /// Reads each part's state and what is wrong with the parts the user turned on.
    func refresh() {
        let registered = mcpListed
            ?? (UserDefaults.standard.bool(forKey: Self.registeredKey) && !UserDefaults.standard.bool(forKey: Self.registrationPendingKey))
        states = integration.states(mcpRegistered: registered)
        isInstalled = !connectParts.isEmpty && connectParts.allSatisfy { states[$0] == true }
        problems = IntegrationHealth.problems(
            wanted: Self.wanted,
            states: states,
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
            let files = connectParts.subtracting([.mcp])
            try await Task.detached { for item in files { try integration.set(item, on: true) } }.value
            want(files, on: true)
            guard connectParts.contains(.mcp) else {
                refresh()
                return
            }
            UserDefaults.standard.set(true, forKey: Self.registrationPendingKey)
            guard let claude else {
                // The other parts still help; the MCP server needs the command run by hand.
                message = String(localized: "Claude Code was not found, so run this in a terminal: \(command)")
                refresh()
                return
            }
            try await Task.detached { try integration.registerMCP { try ClaudeIntegration.run(claude, $0) } }.value
            UserDefaults.standard.set(false, forKey: Self.registrationPendingKey)
            UserDefaults.standard.set(true, forKey: Self.registeredKey)
            want([.mcp], on: true)
        } catch let failure as ClaudeIntegration.Failure {
            message = failure.message
        } catch {
            message = String(localized: "Claude Code could not be run. Run this in a terminal: \(command)")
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
        let integration = integration
        do {
            if item == .mcp {
                guard let claude = ClaudeIntegration.claudeExecutable() else {
                    message = String(localized: "Claude Code was not found. Run this in a terminal: \(preview(item, turningOn: on).content)")
                    return
                }
                try await Task.detached {
                    let run = { (arguments: [String]) in try ClaudeIntegration.run(claude, arguments) }
                    if on { try integration.registerMCP(run: run) } else { try integration.unregisterMCP(run: run) }
                }.value
                UserDefaults.standard.set(on, forKey: Self.registeredKey)
                UserDefaults.standard.set(false, forKey: Self.registrationPendingKey)
                mcpListed = on
            } else {
                try await Task.detached { try integration.set(item, on: on) }.value
            }
            want([item], on: on)
        } catch let failure as ClaudeIntegration.Failure {
            message = failure.message
        } catch {
            message = String(localized: "The change could not be written. Try again.")
        }
        refresh()
    }

    private func want(_ items: Set<IntegrationItem>, on: Bool) {
        var wanted = Self.wanted
        if items.contains(.hooks), on != wanted.contains(.hooks) { IntegrationSignals.recordHooks(on: on, at: Date()) }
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

    /// Claude Code's version and whether it lists komado's MCP server, from its own commands.
    private func askClaudeCode() async {
        // Looked up again each time, so a Claude Code installed or moved since is found.
        await Task.detached { ClaudeIntegration.locateClaude() }.value
        guard let claude = ClaudeIntegration.claudeExecutable() else {
            (claudeVersionOutput, mcpListed) = (nil, nil)
            return
        }
        let get = integration.mcpGetArguments
        let (version, listed) = await Task.detached {
            let version = try? ClaudeIntegration.run(claude, ["--version"], timeout: 10)
            let listed = try? ClaudeIntegration.run(claude, get, timeout: 30)
            return (version.flatMap { $0.status == 0 ? $0.output : nil }, listed.map { $0.status == 0 })
        }.value
        (claudeVersionOutput, mcpListed) = (version, listed)
    }
}

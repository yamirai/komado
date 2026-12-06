// SPDX-License-Identifier: Apache-2.0
import AppKit
import KomadoCore

/// Owns the app's models and receives komado:// links, which arrive before any window exists.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let account: AccountModel
    let connections: ConnectionsModel
    let inbox: InboxModel
    let integration = IntegrationModel()
    let sessions = SessionsModel()
    let updates = Updates()
    let settings = SettingsNavigator()
    let consultSession = ConsultSessionModel(mcpPath: Bundle.main.bundleURL.appending(path: "Contents/MacOS/komado-mcp").path)
    private var notifications: Notifications?
    private let dockPresence = DockPresence()
    private var bridge: BridgeServer?

    override init() {
        LaunchAtLogin().registerOnFirstLaunch()
        // ~/.komado holds the settings (spec 7.8). If config.toml cannot be read, the defaults apply
        // with one-pager HTML kept off the network, and the welcome window says why.
        let home = KomadoHome()
        var config: KomadoConfig
        var problem: String?
        do {
            try home.prepare()
            config = try home.loadConfig()
        } catch {
            config = KomadoConfig(htmlNetwork: .none)
            problem = String(
                localized: "~/.komado/config.toml could not be read (\(String(describing: error))). komado uses \(config.server.absoluteString) with HTML network access off until it is fixed."
            )
        }
        // The organization's profile wins over config.toml where it sets something (D-093).
        config = ManagedSettings.current.applied(to: config)
        account = AccountModel(serverURL: config.server, htmlNetwork: config.htmlNetwork, configProblem: problem)
        connections = ConnectionsModel(account: account)
        inbox = InboxModel(account: account)
        super.init()
        let inbox = inbox
        let notifications = Notifications { id, section in inbox.reveal(id, in: section) }
        account.notify = { notifications.post($0) }
        account.notifyStranded = { notifications.postStranded($0) }
        account.notifyNeglected = { notifications.postNeglected($0) }
        let consultSession = consultSession
        consultSession.notify = { notifications.postConsultSession($0) }
        let settings = settings
        notifications.openConsultSession = { settings.open(.claudeCode) }
        account.notifyClaudeAnswer = { notifications.postClaudeAnswer($0, label: $1) }
        account.notifyResumedAnswer = { id, label in Task { await notifications.postResumedAnswer(questionID: id, label: label) } }
        let account = account
        notifications.undoAnswer = { id in
            guard await account.undoAnswer(id) else { return }
            inbox.reveal(id, in: .toYou)
        }
        let integration = integration
        account.onSignedIn = { integration.offerOnce() }
        account.requestNotificationPermission = { notifications.requestPermission() }
        self.notifications = notifications
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        dockPresence.start()
        Task { await integration.watch() }
        Task { await consultSession.watch() }
        let methods = BridgeMethods(account: account)
        let bridge = BridgeServer(socket: KomadoHome().socket, verifier: CodeSignaturePeerVerifier()) { request in
            await methods.handle(request)
        }
        do {
            try bridge.start()
            self.bridge = bridge
        } catch is BridgeServer.AlreadyServed {
            NSLog("komado: another komado app already answers Claude Code; this one does not")
        } catch {
            // Claude Code cannot reach the app until it is restarted; the app itself still works.
            NSLog("komado: the socket for Claude Code could not be opened: \(error)")
        }
    }

    /// Clicking the Dock icon brings the main window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { inbox.showWindow() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        bridge?.stop()
    }

    /// Invite links (D-061) wait in the connections window for the user to confirm them.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "komado" {
            connections.review(inviteText: url.absoluteString)
        }
    }
}

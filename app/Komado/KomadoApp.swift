// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// The komado app: it stays in the menu bar, shows in the Dock only while one of its windows is
/// open (D-109), and opens at login (spec 7.1).
@main
struct KomadoApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(account: delegate.account, consultSession: delegate.consultSession, settings: delegate.settings, updates: delegate.updates)
        } label: {
            MenuLabel(
                account: delegate.account,
                connections: delegate.connections,
                inbox: delegate.inbox,
                integration: delegate.integration,
                consultSession: delegate.consultSession,
                settings: delegate.settings
            )
        }

        Window("komado", id: "inbox") {
            InboxView(model: delegate.inbox, sessions: delegate.sessions)
        }
        .defaultSize(width: 1100, height: 700)
        .keyboardShortcut("0")
        .commands { KomadoCommands(account: delegate.account, updates: delegate.updates) }

        Window("Welcome to komado", id: "welcome") {
            WelcomeView(account: delegate.account, integration: delegate.integration, settings: delegate.settings)
        }
        .windowResizability(.contentSize)

        Window("Claude Code sessions", id: "sessions") {
            SessionsView(model: delegate.sessions)
        }

        WindowGroup("Claude Code session", id: "session", for: String.self) { $sessionID in
            if let sessionID {
                SessionTerminalView(sessionID: sessionID)
            }
        }

        Settings {
            SettingsView(
                account: delegate.account,
                connections: delegate.connections,
                integration: delegate.integration,
                consultSession: delegate.consultSession,
                navigator: delegate.settings
            )
        }
    }
}

private struct MenuContent: View {
    let account: AccountModel
    let consultSession: ConsultSessionModel
    let settings: SettingsNavigator
    let updates: Updates
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open komado") { show("inbox") }
        if let me = account.me {
            Toggle("Away", isOn: Binding(get: { me.away }, set: { away in Task { await account.setAway(away) } }))
            if let error = account.awayError {
                Text(error)
            }
        }
        Button("Claude Code sessions…") { show("sessions") }
        // The consult session's state, so a stopped one is noticed (spec 8.5).
        if consultSession.state == .stopped {
            Button("Consult session stopped: reopen…") { settings.open(.claudeCode) }
        } else if consultSession.expiresSoon {
            Button("Consult session stops within a day: reopen…") { settings.open(.claudeCode) }
        }
        Button("Settings…") { settings.open(settings.tab) }
            .keyboardShortcut(",")
        if updates.isAvailable {
            Button("Check for Updates…") { updates.checkForUpdates() }
        }
        Divider()
        Button("Quit komado") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    /// A menu bar app is not active when its menu is used, so its windows would open behind others.
    private func show(_ id: String) {
        openWindow(id: id)
        NSApplication.shared.activate()
    }
}

/// The menu bar icon with the number of questions waiting (spec 7.1). It lives as long as the app,
/// so it also opens the window an invite link or a notification asks for.
private struct MenuLabel: View {
    let account: AccountModel
    let connections: ConnectionsModel
    let inbox: InboxModel
    let integration: IntegrationModel
    let consultSession: ConsultSessionModel
    let settings: SettingsNavigator
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: account.me?.away == true ? "moon" : "questionmark.bubble")
            if account.unansweredCount > 0 {
                Text("\(account.unansweredCount)")
            }
        }
        .accessibilityLabel(String(localized: "komado, \(account.unansweredCount) questions waiting"))
        .onChange(of: account.unansweredCount, initial: true) { _, count in DockPresence.setBadge(count) }
        .onChange(of: connections.pendingInvite) { _, invite in
            guard invite != nil else { return }
            settings.open(.connections)
        }
        .onChange(of: inbox.revealRequest) { show("inbox") }
        .onChange(of: account.onboardingRequest) { show("welcome") }
        // The first sign-in on this Mac ends on the first-run window's optional steps.
        .onChange(of: integration.offerRequest) { show("welcome") }
        .onChange(of: consultSession.revealRequest) { settings.open(.claudeCode) }
        .onChange(of: consultSession.attachRequest) { openWindow(id: "session", value: ConsultSessionLauncher.sessionName) }
        .onChange(of: settings.openRequest) {
            openSettings()
            NSApplication.shared.activate()
        }
    }

    private func show(_ id: String) {
        openWindow(id: id)
        NSApplication.shared.activate()
    }
}

// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// The komado app: it stays in the menu bar and not in the Dock (LSUIElement), and opens at login
/// (spec 7.1). Decisions are made in the main window only; the menu has no way to decide.
@main
struct KomadoApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(account: delegate.account, sideWindow: delegate.sideWindow, updates: delegate.updates)
        } label: {
            MenuLabel(
                account: delegate.account,
                connections: delegate.connections,
                inbox: delegate.inbox,
                integration: delegate.integration,
                sideWindow: delegate.sideWindow
            )
        }

        Window("Inbox", id: "inbox") {
            InboxView(model: delegate.inbox, sessions: delegate.sessions)
        }
        .defaultSize(width: 1100, height: 700)

        Window("komado", id: "welcome") {
            WelcomeView(account: delegate.account)
        }
        .windowResizability(.contentSize)

        Window("Claude Code", id: "integration") {
            IntegrationView(model: delegate.integration)
        }
        .windowResizability(.contentSize)

        Window("Connections", id: "connections") {
            ConnectionsView(model: delegate.connections)
        }
        .windowResizability(.contentSize)

        Window("Side window", id: "side") {
            SideWindowView(model: delegate.sideWindow)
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
    }
}

private struct MenuContent: View {
    let account: AccountModel
    let sideWindow: SideWindowModel
    let updates: Updates
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Inbox…") { show("inbox") }
        if let me = account.me {
            Toggle("Away", isOn: Binding(get: { me.away }, set: { away in Task { await account.setAway(away) } }))
            if let error = account.awayError {
                Text(error)
            }
        }
        Button("Connections…") { show("connections") }
        Button("Connect Claude Code…") { show("integration") }
        Button("Side window…") { show("side") }
        Button("Claude Code sessions…") { show("sessions") }
        // The side window's state, so a stopped one is noticed (spec 8.5).
        if sideWindow.state == .stopped {
            Button("Side window stopped: reopen…") { show("side") }
        } else if sideWindow.expiresSoon {
            Button("Side window stops within a day: reopen…") { show("side") }
        }
        Button("Account…") { show("welcome") }
        if updates.isAvailable {
            Button("Check for Updates…") { updates.checkForUpdates() }
        }
        if account.me != nil {
            Button("Export my data…") { Task { await DataExportPanel.run(account) } }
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
    let sideWindow: SideWindowModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: account.me?.away == true ? "moon" : "questionmark.bubble")
            if account.unansweredCount > 0 {
                Text("\(account.unansweredCount)")
            }
        }
        .accessibilityLabel(String(localized: "komado, \(account.unansweredCount) questions waiting"))
        .onChange(of: connections.pendingInvite) { _, invite in
            guard invite != nil else { return }
            show("connections")
        }
        .onChange(of: inbox.revealRequest) { show("inbox") }
        .onChange(of: integration.offerRequest) { show("integration") }
        .onChange(of: sideWindow.revealRequest) { show("side") }
    }

    private func show(_ id: String) {
        openWindow(id: id)
        NSApplication.shared.activate()
    }
}

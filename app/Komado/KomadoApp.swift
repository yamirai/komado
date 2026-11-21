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
            MenuContent()
        } label: {
            MenuLabel(connections: delegate.connections)
        }

        Window("Inbox", id: "inbox") {
            InboxView(model: delegate.inbox)
        }
        .defaultSize(width: 1100, height: 700)

        Window("komado", id: "welcome") {
            WelcomeView(account: delegate.account)
        }
        .windowResizability(.contentSize)

        Window("Connections", id: "connections") {
            ConnectionsView(model: delegate.connections)
        }
        .windowResizability(.contentSize)
    }
}

private struct MenuContent: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Inbox…") { show("inbox") }
        Button("Connections…") { show("connections") }
        Button("Account…") { show("welcome") }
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

/// The menu bar icon. It lives as long as the app, so it also opens the connections window when an
/// invite link arrives.
private struct MenuLabel: View {
    let connections: ConnectionsModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: "questionmark.bubble")
            .onChange(of: connections.pendingInvite) { _, invite in
                guard invite != nil else { return }
                openWindow(id: "connections")
                NSApplication.shared.activate()
            }
    }
}

// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// The komado app: it stays in the menu bar and not in the Dock (LSUIElement), and opens at login
/// (spec 7.1). Decisions are made in the main window only; the menu has no way to decide.
@main
struct KomadoApp: App {
    @State private var account: AccountModel
    @State private var connections: ConnectionsModel
    @Environment(\.openWindow) private var openWindow

    init() {
        LaunchAtLogin().registerOnFirstLaunch()
        // ~/.komado holds the settings (spec 7.8); a broken config.toml falls back to the defaults.
        let home = KomadoHome()
        let config = (try? home.prepare()).flatMap { try? home.loadConfig() } ?? KomadoConfig()
        let account = AccountModel(serverURL: config.server)
        _account = State(initialValue: account)
        _connections = State(initialValue: ConnectionsModel(account: account))
    }

    var body: some Scene {
        MenuBarExtra("komado", systemImage: "questionmark.bubble") {
            Button("Connections…") { openWindow(id: "connections") }
            Button("Account…") { openWindow(id: "welcome") }
            Divider()
            Button("Quit komado") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }

        Window("komado", id: "welcome") {
            WelcomeView(account: account)
        }
        .windowResizability(.contentSize)

        Window("Connections", id: "connections") {
            ConnectionsView(model: connections)
                // komado://invite links from a browser or a message (D-061).
                .onOpenURL { url in Task { await connections.connect(inviteText: url.absoluteString) } }
        }
        .windowResizability(.contentSize)
        .handlesExternalEvents(matching: ["invite"])
    }
}

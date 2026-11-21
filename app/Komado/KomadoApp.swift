// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// The komado app: it stays in the menu bar and not in the Dock (LSUIElement), and opens at login
/// (spec 7.1). Decisions are made in the main window only; the menu has no way to decide.
@main
struct KomadoApp: App {
    @State private var account: AccountModel
    @Environment(\.openWindow) private var openWindow

    init() {
        LaunchAtLogin().registerOnFirstLaunch()
        // ~/.komado holds the settings (spec 7.8); a broken config.toml falls back to the defaults.
        let home = KomadoHome()
        let config = (try? home.prepare()).flatMap { try? home.loadConfig() } ?? KomadoConfig()
        _account = State(initialValue: AccountModel(serverURL: config.server))
    }

    var body: some Scene {
        MenuBarExtra("komado", systemImage: "questionmark.bubble") {
            Button("Account…") { openWindow(id: "welcome") }
            Divider()
            Button("Quit komado") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }

        Window("komado", id: "welcome") {
            WelcomeView(account: account)
        }
        .windowResizability(.contentSize)
    }
}

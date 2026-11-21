// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// The komado app: it stays in the menu bar and not in the Dock (LSUIElement), and opens at login
/// (spec 7.1). Decisions are made in the main window only; the menu has no way to decide.
@main
struct KomadoApp: App {
    init() {
        LaunchAtLogin().registerOnFirstLaunch()
    }

    var body: some Scene {
        MenuBarExtra("komado", systemImage: "questionmark.bubble") {
            Button("Quit komado") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}

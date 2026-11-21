// SPDX-License-Identifier: Apache-2.0
import AppKit
import KomadoCore
import UniformTypeIdentifiers

/// Saves the user's questions and decisions to a JSON file they choose (D-084).
@MainActor
enum DataExportPanel {
    static func run(_ account: AccountModel) async {
        guard let me = account.me?.userId else { return }
        let export = await DataExport.make(from: account.store, server: account.serverURL, me: me, now: Date())
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "komado-export.json"
        NSApplication.shared.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try export.encoded().write(to: url, options: .atomic)
        } catch {
            let alert = NSAlert()
            alert.messageText = String(localized: "The export could not be saved.")
            alert.runModal()
        }
    }
}

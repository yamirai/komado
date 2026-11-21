// SPDX-License-Identifier: Apache-2.0
import AppKit
import KomadoCore
import UniformTypeIdentifiers

/// Saves the user's questions and decisions to a JSON file they choose (D-084).
@MainActor
enum DataExportPanel {
    private static var isRunning = false

    static func run(_ account: AccountModel) async {
        guard !isRunning, let me = account.me?.userId else { return }
        isRunning = true
        defer { isRunning = false }
        NSApplication.shared.activate()
        // Until the first sync has finished, the synced data is not yet all of it.
        guard account.syncRevision > 0 else {
            alert(String(localized: "komado is still fetching your data. Try again in a moment."))
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "komado-export.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Read after choosing, and only for the user who asked.
        guard account.me?.userId == me else { return }
        let export = await DataExport.make(from: account.store, server: account.serverURL, me: me, now: Date())
        do {
            try export.encoded().write(to: url, options: .atomic)
        } catch {
            alert(String(localized: "The export could not be saved."), detail: error.localizedDescription)
        }
    }

    private static func alert(_ message: String, detail: String? = nil) {
        let alert = NSAlert()
        alert.messageText = message
        if let detail { alert.informativeText = detail }
        alert.runModal()
    }
}

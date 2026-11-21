// SPDX-License-Identifier: Apache-2.0
import AppKit
import Foundation
import KomadoCore

/// Opens the side window (spec 8.5) and remembers when, for the /loop expiry.
@MainActor
@Observable
final class SideWindowModel {
    private let launcher: SideWindowLauncher
    private(set) var isOpening = false
    private(set) var message: String?
    static let openedAtKey = "sideWindowOpenedAt"

    init(mcpPath: String) {
        launcher = SideWindowLauncher(mcpPath: mcpPath)
    }

    func open() async {
        message = nil
        guard let claude = ClaudeIntegration.claudeExecutable() else {
            message = String(localized: "Claude Code was not found.")
            return
        }
        isOpening = true
        defer { isOpening = false }
        let launcher = launcher
        do {
            _ = try await Task.detached {
                try launcher.open { arguments, directory in try ClaudeIntegration.run(claude, arguments, in: directory) }
            }.value
            UserDefaults.standard.set(Date(), forKey: Self.openedAtKey)
            // The user types /loop; the app only puts it on the clipboard.
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(SideWindowLauncher.loopCommand, forType: .string)
            message = String(
                localized: "The side window started. Open it in Terminal with \(SideWindowLauncher.attachCommand), then paste \(SideWindowLauncher.loopCommand), which is on the clipboard."
            )
        } catch let failure as ClaudeIntegration.Failure {
            message = failure.message
        } catch {
            message = String(localized: "Claude Code could not be run.")
        }
    }
}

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
    /// Whether the side window is watching, as last checked.
    private(set) var state: SideWindowWatch.State = .notOpened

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
            SideWindowWatch.recordOpened(at: Date())
            state = SideWindowWatch.load().state(now: Date(), listed: nil)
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

    /// Checks every five minutes whether the side window still runs (spec 8.5); runs for the app's
    /// lifetime.
    func watch() async {
        while !Task.isCancelled {
            await check()
            try? await Task.sleep(for: .seconds(300))
        }
    }

    private func check() async {
        let watch = SideWindowWatch.load()
        guard watch.openedAt != nil else {
            state = .notOpened
            return
        }
        var listed: Bool?
        if let claude = ClaudeIntegration.claudeExecutable() {
            let home = launcher.home.root
            listed = await Task.detached {
                guard let result = try? ClaudeIntegration.run(claude, ["agents", "--json"], timeout: 15), result.status == 0 else {
                    return nil
                }
                return SideWindowWatch.isListed(in: Data(result.output.utf8), directory: home)
            }.value
        }
        state = watch.state(now: Date(), listed: listed)
    }
}

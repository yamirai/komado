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
    /// Asks the menu bar to open the side window's window; changed by a notification.
    private(set) var revealRequest = 0
    /// Asks the side window's window to show the session in a terminal; changed once it is open.
    private(set) var attachRequest = 0
    var notify: (@MainActor (SideWindowWatch.Notice) -> Void)?
    /// Files in ~/.komado the user edited whose default changed since (spec 7.8).
    private(set) var updates: [SideWindowFiles.Update] = []

    init(mcpPath: String) {
        launcher = SideWindowLauncher(mcpPath: mcpPath)
    }

    func reveal() { revealRequest += 1 }

    /// Brings the files komado still owns up to date and lists the edited ones with a new default.
    func refreshFiles() {
        do {
            try launcher.home.prepare()
            updates = try SideWindowFiles.write(into: launcher.home)
        } catch {
            message = String(localized: "The files in ~/.komado could not be written.")
        }
    }

    func resolve(_ update: SideWindowFiles.Update, accept: Bool) {
        do {
            try SideWindowFiles.resolve(update, accept: accept, in: launcher.home)
        } catch {
            message = String(localized: "The files in ~/.komado could not be written.")
        }
        refreshFiles()
    }

    /// Whether the expiry is within a day, for the menu.
    var expiresSoon: Bool { SideWindowWatch.isExpiringSoon(state, now: Date()) }
    /// Whether `claude agents --json` listed the side window at the last check; nil when unknown.
    private var listed: Bool?

    /// Opens the side window, or reopens it: a new or continued one starts /loop itself, and a
    /// running one only needs /loop again, which the user pastes (spec 8.5, D-086).
    func open() async {
        message = nil
        guard let claude = ClaudeIntegration.claudeExecutable() else {
            message = String(localized: "Claude Code was not found.")
            return
        }
        isOpening = true
        defer { isOpening = false }
        let launcher = launcher
        // A session still listed only needs /loop again; one that is gone is continued.
        let needsSession = state == .notOpened || (state == .stopped && listed != true)
        let resuming = state == .stopped
        do {
            if needsSession {
                updates = try await Task.detached {
                    try launcher.open(resuming: resuming) { arguments, directory in
                        try ClaudeIntegration.run(claude, arguments, in: directory)
                    }
                }.value
            }
            let now = Date()
            SideWindowWatch.recordOpened(at: now)
            state = .running(expires: now + SideWindowWatch.lifetime)
            if needsSession {
                message = String(localized: "The side window is open and watching for new questions.")
            } else {
                // A running session takes no startup prompt, and the app never types into it.
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(SideWindowLauncher.loopCommand, forType: .string)
                message = String(
                    localized: "The side window is open. Paste \(SideWindowLauncher.loopCommand), which is on the clipboard, into it to start watching."
                )
            }
            attachRequest += 1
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
        // A recent komado_inbox call already shows it is alive.
        let quiet = Date().timeIntervalSince(watch.lastInboxCall ?? .distantPast) > SideWindowWatch.silence / 2
        if quiet, let claude = ClaudeIntegration.claudeExecutable() {
            let home = launcher.home.root
            listed = await Task.detached {
                ClaudeSession.list(claude: claude).map { SideWindowWatch.isListed(in: $0, directory: home) }
            }.value
        }
        // Opened again while this check waited: its result is about the earlier one.
        guard SideWindowWatch.load().openedAt == watch.openedAt else { return }
        self.listed = listed
        state = watch.state(now: Date(), listed: listed)
        if let notice = SideWindowWatch.takeNotice(for: state, now: Date()) { notify?(notice) }
    }
}

// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore

/// Claude Code's sessions, read from `claude agents --json` while a window that shows them is open
/// (spec 7.6). komado does not read ~/.claude/jobs/ itself.
@MainActor
@Observable
final class SessionsModel {
    private(set) var sessions: [ClaudeSession] = []
    /// Why the list could not be read, if it could not.
    private(set) var problem: String?
    private var lastRead: Date?
    /// Only the newest read's result is kept when reads overlap.
    private var generation = 0

    /// Reads the list every 15 seconds until the caller's task is cancelled.
    func watch() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: .seconds(15))
        }
    }

    /// Reads the list unless it was read in the last 10 seconds, for views that only glance at it.
    func refreshIfStale() async {
        if let lastRead, Date().timeIntervalSince(lastRead) < 10 { return }
        await refresh()
    }

    func refresh() async {
        generation += 1
        let current = generation
        lastRead = Date()
        guard let claude = ClaudeIntegration.claudeExecutable() else {
            (sessions, problem) = ([], String(localized: "Claude Code was not found."))
            return
        }
        let listed = await Task.detached { ClaudeSession.list(claude: claude) }.value
        guard current == generation else { return }
        if let listed {
            (sessions, problem) = (listed, nil)
        } else {
            (sessions, problem) = ([], String(localized: "Claude Code's sessions could not be read."))
        }
    }
}

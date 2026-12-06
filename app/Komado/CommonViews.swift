// SPDX-License-Identifier: Apache-2.0
import AppKit
import KomadoAPI
import KomadoCore
import SwiftUI

extension Components.Schemas.Question {
    /// How long the question has waited, as in "12 minutes ago".
    var waitingText: String { createdAt.formatted(.relative(presentation: .named)) }

    /// The thread's name and the question's place in it, such as "Book form · Placement (2/3)".
    var threadText: String {
        [card.thread.title, card.thread.step].compactMap { $0 }.joined(separator: " · ")
    }
}

/// The mark of the option the asker's Claude recommends, the same on every card.
struct RecommendedBadge: View {
    var body: some View {
        Text("Recommended").font(.caption.bold())
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(.quaternary))
    }
}

/// Copies the open question for the user's own Claude session, and says so for a moment (spec 7.2).
struct CopyForClaudeButton: View {
    let inbox: InboxModel
    let questionID: String

    var body: some View {
        let copied = inbox.copiedQuestionID == questionID
        Button {
            inbox.copyForClaude()
        } label: {
            Label(copied ? String(localized: "Copied") : String(localized: "Copy for Claude"), systemImage: copied ? "checkmark" : "doc.on.doc")
        }
        .help("Copy this question to paste into your own Claude Code session")
    }
}

extension OpenWindowAction {
    /// Opens the window in front: a menu bar app is not active when its popover is used, so the
    /// window would otherwise open behind others.
    func inFront(id: String) {
        callAsFunction(id: id)
        NSApplication.shared.activate()
    }
}

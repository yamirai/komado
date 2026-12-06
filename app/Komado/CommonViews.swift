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

/// Away, with why it could not be changed; the same switch in the popover, the main window and
/// the Settings window (spec 7.1).
struct AwayToggle: View {
    let account: AccountModel
    var showsDetail = false
    /// Off where the switch sits in a narrow row; that place shows the error on a line of its own.
    var showsError = true

    var body: some View {
        if let me = account.me {
            Toggle(isOn: Binding(get: { me.away }, set: { away in Task { await account.setAway(away) } })) {
                Text("Away")
                if showsDetail {
                    Text("Stops notifications on this Mac and tells askers that you are away.")
                }
            }
            .help("Stops notifications on this Mac and tells askers that you are away.")
            if showsError, let error = account.awayError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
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

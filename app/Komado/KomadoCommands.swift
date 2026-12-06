// SPDX-License-Identifier: Apache-2.0
import SwiftUI

/// The main window's inbox, while that window is the one in front; the menu commands act on it.
struct InboxFocusKey: FocusedValueKey {
    typealias Value = InboxModel
}

extension FocusedValues {
    var inbox: InboxModel? {
        get { self[InboxFocusKey.self] }
        set { self[InboxFocusKey.self] = newValue }
    }
}

/// The app menu while komado shows in the Dock (D-109): every keyboard shortcut also has a labeled
/// menu item.
struct KomadoCommands: Commands {
    let account: AccountModel
    let updates: Updates
    @FocusedValue(\.inbox) private var inbox

    var body: some Commands {
        // Every window has a single instance; there is nothing to make a new one of.
        CommandGroup(replacing: .newItem) {}
        CommandGroup(after: .appSettings) {
            if updates.isAvailable {
                Button("Check for Updates…") { updates.checkForUpdates() }
            }
        }
        CommandGroup(after: .saveItem) {
            Button("Export My Data…") { Task { await DataExportPanel.run(account) } }
                .disabled(account.me == nil)
        }
        CommandGroup(before: .sidebar) {
            Button("For You") { inbox?.section = .toYou }
                .keyboardShortcut("1")
                .disabled(inbox == nil)
            Button("Sent") { inbox?.section = .fromYou }
                .keyboardShortcut("2")
                .disabled(inbox == nil)
            Button("Decision Log") { inbox?.section = .decisions }
                .keyboardShortcut("3")
                .disabled(inbox == nil)
            Button("Sessions") { inbox?.showsSessions = true }
                .keyboardShortcut("4")
                .disabled(inbox == nil)
            Divider()
            Button("Refresh") { Task { await inbox?.refresh() } }
                .keyboardShortcut("r")
                .disabled(inbox == nil)
            Divider()
        }
        CommandMenu("Question") {
            Button("Decide") {
                guard let inbox, let open = inbox.openCard else { return }
                Task { await inbox.decide(open) }
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(inbox?.canDecide != true)
            Button("Ask for Clarification…") { inbox?.isAskingForClarification = true }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(inbox?.canAskForClarification != true)
            Button("Forward…") { inbox?.isForwarding = true }
                .disabled(inbox?.canForward != true)
            Divider()
            Button("Next Question") { inbox?.selectNext() }
                .keyboardShortcut("]")
                .disabled(inbox == nil)
            Button("Previous Question") { inbox?.selectPrevious() }
                .keyboardShortcut("[")
                .disabled(inbox == nil)
        }
    }
}

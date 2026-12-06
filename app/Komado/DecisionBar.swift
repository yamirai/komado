// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// The bar under a card waiting for the user (spec 7.2): a note, then one button that decides,
/// with ⌘↩. An answer can be undone for 10 seconds before it is sent.
struct DecisionBar: View {
    @Bindable var model: InboxModel
    let open: InboxModel.OpenCard
    /// The bar shows a clarification request in place of the decision while this is on.
    @State private var askingForClarification = false
    @State private var forwarding = false

    var body: some View {
        if askingForClarification {
            VStack(alignment: .leading, spacing: 8) {
                ReplyComposer(
                    model: model,
                    questionID: open.questionID,
                    prompt: "What do you need to know to decide?",
                    sendLabel: "Ask for clarification"
                ) { askingForClarification = false }
                Button("Stop asking for clarification") { askingForClarification = false }
                    .buttonStyle(.link)
            }
            .padding(12)
            .background(.bar)
        } else {
            decisionBody
        }
    }

    private var decisionBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.isShowingDraft(for: open.questionID) {
                HStack {
                    Label("Claude drafted this answer.", systemImage: "pencil.and.outline")
                    Spacer()
                    Button("Edit") { model.editDraft() }
                    Button("Discard") { model.discardDraft() }
                }
                .font(.callout)
            }
            TextField(open.card.kind == .open ? "Your answer" : "Note (optional)", text: $model.note, axis: .vertical)
                .lineLimit(1...4)
            HStack {
                // Only an open question can be put on hold for a clarification (spec 4).
                if open.state == .open {
                    Button("Ask for clarification…") { askingForClarification = true }
                }
                // Forwarding is for a question still waiting for this user (spec 4).
                if open.state == .open || open.state == .clarifying {
                    Button("Forward…") { forwarding = true }
                    .popover(isPresented: $forwarding) {
                        PersonPicker(
                            title: "Forward to",
                            load: { await model.forwardTargets(for: open.questionID) },
                            choose: { await model.forward(open.questionID, to: $0.handle) },
                            done: { forwarding = false }
                        )
                    }
                }
                Spacer()
                Button(
                    model.isShowingDraft(for: open.questionID, unchanged: true)
                        ? String(localized: "Send as is")
                        : AnswerDraft.buttonLabel(card: open.card, optionID: model.chosenOptionID)
                ) {
                    Task { await model.decide(open) }
                }
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.borderedProminent)
                .disabled(model.draft(for: open) == nil)
            }
        }
        .padding(12)
        .background(.bar)
    }
}

/// "Decided on …. Undo", shown while the last answer waits to be sent; or why the server refused
/// the last answer (spec 4).
struct UndoBanner: View {
    let model: InboxModel

    var body: some View {
        if let refused = model.refusal {
            HStack {
                Image(systemName: "exclamationmark.triangle")
                Text(refused.refusal.message)
                Spacer()
                if refused.refusal == .changed {
                    Button("Open the question") { model.openRefused() }
                }
                Button("OK") { model.dismissRefusal() }
            }
            .padding(8)
            .background(.orange.opacity(0.2))
        } else if let submitted = model.submitted {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(submitted.label)
                    Spacer()
                    // No ⌘Z: it belongs to undoing typing in the note.
                    Button("Undo") { Task { await model.undo() } }
                }
                if let warning = model.saveWarning {
                    Text(warning).font(.caption)
                }
            }
            .padding(8)
            .background(.yellow.opacity(0.2))
        }
    }
}

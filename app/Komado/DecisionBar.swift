// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// The bar under a card waiting for the user (spec 7.2): a note, then one button that decides,
/// with ⌘↩. The answer is sent at once.
struct DecisionBar: View {
    @Bindable var model: InboxModel
    let open: InboxModel.OpenCard

    var body: some View {
        if model.isAskingForClarification {
            VStack(alignment: .leading, spacing: 8) {
                ReplyComposer(
                    model: model,
                    questionID: open.questionID,
                    prompt: "What do you need to know to decide?",
                    sendLabel: "Ask for clarification"
                ) { model.isAskingForClarification = false }
                Button("Stop asking for clarification") { model.isAskingForClarification = false }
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
            TextField(open.card.kind == .open ? "Your answer" : "Note (optional)", text: $model.note, axis: .vertical)
                .lineLimit(1...4)
            HStack {
                if model.canAskForClarification {
                    Button("Ask for clarification…") { model.isAskingForClarification = true }
                }
                Spacer()
                Button(model.decideLabel(for: open)) {
                    Task { await model.decide(open) }
                }
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.borderedProminent)
                .disabled(model.answer(for: open) == nil)
            }
        }
        .padding(12)
        .background(.bar)
    }
}

/// Why the server did not take the last answer (spec 4).
struct RefusalBanner: View {
    let model: InboxModel

    var body: some View {
        if let refused = model.refusal {
            HStack {
                Image(systemName: "exclamationmark.triangle")
                Text(refused.refusal.message)
                Spacer()
                if refused.refusal == .changed || refused.refusal == .notSent {
                    Button("Open the question") { model.openRefused() }
                }
                Button("OK") { model.dismissRefusal() }
            }
            .padding(8)
            .background(.orange.opacity(0.2))
        }
    }
}

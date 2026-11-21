// SPDX-License-Identifier: Apache-2.0
import KomadoCore
import SwiftUI

/// The bar under a card waiting for the user (spec 7.2): a note, then one button that decides,
/// with ⌘↩. An answer can be undone for 10 seconds before it is sent.
struct DecisionBar: View {
    @Bindable var model: InboxModel
    let open: InboxModel.OpenCard

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(open.card.kind == .open ? "Your answer" : "Note (optional)", text: $model.note, axis: .vertical)
                .lineLimit(1...4)
            HStack {
                Spacer()
                Button(AnswerDraft.buttonLabel(card: open.card, optionID: model.chosenOptionID)) {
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

/// "Decided on …. Undo", shown while the last answer waits to be sent.
struct UndoBanner: View {
    let model: InboxModel

    var body: some View {
        if let submitted = model.submitted {
            HStack {
                Text(submitted.label)
                Spacer()
                Button("Undo") { Task { await model.undo() } }
                    .keyboardShortcut("z", modifiers: .command)
            }
            .padding(8)
            .background(.yellow.opacity(0.2))
        }
    }
}

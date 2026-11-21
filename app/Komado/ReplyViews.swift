// SPDX-License-Identifier: Apache-2.0
import KomadoAPI
import KomadoCore
import SwiftUI

/// The clarification requests and supplements on a question, oldest first (spec 4, 7.2).
struct ReplyList: View {
    let model: InboxModel
    let questionID: String
    @State private var replies: [Components.Schemas.Reply] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(replies, id: \.id) { reply in
                VStack(alignment: .leading, spacing: 2) {
                    Text(reply.kind == .clarification ? "Clarification from \(reply.author.displayName)" : "Supplement from \(reply.author.displayName)")
                        .font(.caption.bold())
                    Text(reply.body).textSelection(.enabled)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary))
            }
        }
        .task(id: "\(questionID)-\(model.syncRevision)") { replies = await model.replies(for: questionID) }
    }
}

/// A field and a send button for a reply: a clarification request or a supplement.
struct ReplyComposer: View {
    let model: InboxModel
    let questionID: String
    let prompt: LocalizedStringKey
    let sendLabel: LocalizedStringKey
    var onSent: () -> Void = {}
    @State private var text = ""
    @State private var sending = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(prompt, text: $text, axis: .vertical).lineLimit(1...4)
            HStack {
                if let message { Text(message).foregroundStyle(.red).font(.caption) }
                Spacer()
                Button(sendLabel) {
                    Task {
                        sending = true
                        message = await model.reply(to: questionID, body: text)
                        sending = false
                        if message == nil {
                            text = ""
                            onSent()
                        }
                    }
                }
                .disabled(sending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}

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
        // Full width and alike for both sides; the heading says whose it is (design: ReplyThread).
        VStack(alignment: .leading, spacing: 8) {
            ForEach(replies, id: \.id) { reply in
                VStack(alignment: .leading, spacing: 4) {
                    Text(heading(reply))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(reply.body).font(.callout).textSelection(.enabled)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.bgTertiary, in: .rect(cornerRadius: 8))
            }
        }
        .task(id: "\(questionID)-\(model.syncRevision)") { replies = await model.replies(for: questionID) }
    }

    private func heading(_ reply: Components.Schemas.Reply) -> String {
        let who = reply.kind.known == .clarification
            ? String(localized: "Clarification from \(reply.author.displayName)")
            : String(localized: "Supplement from \(reply.author.displayName)")
        return "\(who) · \(reply.createdAt.formatted(date: .omitted, time: .shortened))"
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
                if let message { Text(message).foregroundStyle(Color.textError).font(.caption) }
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

/// Choosing one of the user's connections, to resend a question to.
struct PersonPicker: View {
    let title: LocalizedStringKey
    let load: () async -> [Components.Schemas.UserSummary]
    /// Sends to the chosen person; nil when it went through, otherwise why not.
    let choose: (Components.Schemas.UserSummary) async -> String?
    let done: () -> Void
    @State private var people: [Components.Schemas.UserSummary] = []
    @State private var message: String?
    @State private var sending = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            if people.isEmpty {
                Text("None of your connections can take this question.").foregroundStyle(.secondary)
            }
            ForEach(people, id: \.userId) { person in
                Button {
                    Task {
                        sending = true
                        message = await choose(person)
                        sending = false
                        if message == nil { done() }
                    }
                } label: {
                    Text("\(person.displayName) \(person.handle)").frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .disabled(sending)
            }
            if let message { Text(message).foregroundStyle(Color.textError).font(.caption) }
        }
        .padding()
        .frame(width: 280)
        .task { people = await load() }
    }
}

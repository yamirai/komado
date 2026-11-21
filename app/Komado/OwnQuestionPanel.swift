// SPDX-License-Identifier: Apache-2.0
import KomadoAPI
import KomadoCore
import SwiftUI

/// Under the user's own question (spec 7.2 "From you"): its state, what has happened so far, and
/// cancel while nobody has decided.
struct OwnQuestionPanel: View {
    let model: InboxModel
    let question: Question
    @State private var history: [QuestionHistory.Entry] = []
    @State private var confirmingCancel = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                StateBadge(state: question.state)
                Spacer()
                if QuestionHistory.canCancel(question) {
                    Button("Cancel question…", role: .destructive) { confirmingCancel = true }
                }
            }
            ForEach(Array(history.enumerated()), id: \.offset) { _, entry in
                HStack(alignment: .top) {
                    Text(entry.at.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 140, alignment: .leading)
                    Text(describe(entry))
                }
            }
            if let message {
                Text(message).foregroundStyle(.red)
            }
        }
        .padding(12)
        .background(.bar)
        .task(id: question.version) {
            history = (try? await model.questions.detail(question.id)).map(QuestionHistory.entries(of:)) ?? []
        }
        .confirmationDialog("Cancel this question?", isPresented: $confirmingCancel) {
            Button("Cancel question", role: .destructive) {
                Task {
                    do {
                        try await model.cancel(question)
                    } catch QuestionsService.Failure.refused(let refusal) {
                        message = refusal.message
                    } catch {
                        message = String(localized: "The question could not be cancelled. Try again.")
                    }
                }
            }
        } message: {
            Text("\(question.recipient?.displayName ?? question.card.to) will no longer see it.")
        }
    }

    private func describe(_ entry: QuestionHistory.Entry) -> String {
        let who = entry.by.map { " · \($0)" } ?? ""
        switch entry.step {
        case .sent: return String(localized: "Sent\(who)")
        case .clarification(let body): return String(localized: "Asked for clarification\(who): \(body)")
        case .supplement(let body): return String(localized: "Added\(who): \(body)")
        case .decided: return String(localized: "Decided\(who)")
        case .delivered: return String(localized: "Delivered to the session")
        case .cancelled: return String(localized: "Cancelled\(who)")
        }
    }
}

struct StateBadge: View {
    let state: Components.Schemas.QuestionState

    var body: some View {
        Text(label).font(.caption.bold()).padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.2)))
    }

    private var label: String {
        switch state {
        case .open: String(localized: "Waiting")
        case .clarifying: String(localized: "Clarification requested")
        case .decided: String(localized: "Decided")
        case .delivered: String(localized: "Delivered")
        case .cancelled: String(localized: "Cancelled")
        }
    }

    private var color: Color {
        switch state {
        case .clarifying: .orange
        case .decided, .delivered: .green
        case .cancelled: .secondary
        case .open: .blue
        }
    }
}

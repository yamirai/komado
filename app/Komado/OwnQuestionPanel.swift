// SPDX-License-Identifier: Apache-2.0
import KomadoAPI
import KomadoCore
import SwiftUI

/// Under the user's own question (spec 7.2 "Sent"): its state, what has happened so far, and
/// cancel while nobody has decided.
struct OwnQuestionPanel: View {
    let model: InboxModel
    let question: Question
    @State private var history: [QuestionHistory.Entry] = []
    @State private var confirmingCancel = false
    @State private var resending = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if QuestionHistory.hasInvalidRecipient(question) {
                NoticeBand(tone: .error, message: String(localized: "Invalid recipient: their account was deleted. Resend the question to someone else."))
            } else if let me = model.myUserID {
                // Looked at again every minute, so the notice appears when the four hours pass.
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    if NeglectedQuestions.isNeglected(question, me: me, now: context.date) {
                        NoticeBand(tone: .warning, message: String(localized: "No answer for four hours. Change the recipient?"))
                    }
                }
            }
            HStack {
                StateBadge(state: question.state)
                Spacer()
                Button("Resend to another recipient…") { resending = true }
                    .popover(isPresented: $resending) {
                        PersonPicker(
                            title: "Resend to",
                            load: { await model.resendTargets(for: question) },
                            choose: { await model.resend(question, to: $0.handle) },
                            done: { resending = false }
                        )
                    }
                if QuestionHistory.canCancel(question) {
                    Button("Cancel question", role: .destructive) { confirmingCancel = true }
                }
            }
            // Its own scroll, so a long history never squeezes the card above.
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(history.enumerated()), id: \.offset) { _, entry in
                        HStack(alignment: .top) {
                            Text(entry.at.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 140, alignment: .leading)
                            Text(describe(entry))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 160)
            if question.state.known == .clarifying {
                ReplyComposer(
                    model: model,
                    questionID: question.id,
                    prompt: "Answer the clarification request",
                    sendLabel: "Send supplement"
                )
            }
            if let message {
                Text(message).foregroundStyle(Color.textError)
            }
        }
        .padding(12)
        .background(.bar)
        .task(id: question.version) {
            history = await model.history(of: question)
        }
        .confirmationDialog("Cancel this question?", isPresented: $confirmingCancel) {
            Button("Cancel question", role: .destructive) {
                Task {
                    do {
                        try await model.cancel(question)
                    } catch QuestionsService.Failure.refused(let refusal) {
                        message = refusal.cancelMessage
                    } catch QuestionsService.Failure.gone {
                        message = String(localized: "This question is no longer there.")
                    } catch where KomadoSession.requiresSignIn(error) {
                        message = nil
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
        case .delivered: return String(localized: "Delivered to the agent")
        case .cancelled: return String(localized: "Cancelled\(who)")
        }
    }
}

struct StateBadge: View {
    let state: Components.Schemas.QuestionState

    var body: some View {
        Badge(title: label, tone: tone, systemImage: systemImage)
    }

    private var label: String {
        switch state.known {
        case .open: String(localized: "Waiting")
        case .clarifying: String(localized: "Supplement needed")
        case .decided: String(localized: "Decided")
        case .delivered: String(localized: "Delivered to the agent")
        case .cancelled: String(localized: "Cancelled")
        // A state added in a later version: shown as the server names it (D-129).
        case nil: state.rawValue
        }
    }

    /// Neutral, warning or success, told apart by the words and, for the two done states, an icon
    /// (design: Badge).
    private var tone: Badge.Tone {
        switch state.known {
        case .clarifying: .warning
        case .decided, .delivered: .success
        case .open, .cancelled, nil: .neutral
        }
    }

    private var systemImage: String? {
        switch state.known {
        case .decided: "checkmark"
        case .delivered: "arrow.right"
        case .open, .clarifying, .cancelled, nil: nil
        }
    }
}

/// Shown in place of the state for a question whose recipient's account is gone (spec 4).
struct InvalidRecipientBadge: View {
    var body: some View {
        Badge(title: String(localized: "Invalid recipient"), tone: .error)
    }
}

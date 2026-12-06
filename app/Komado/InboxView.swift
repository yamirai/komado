// SPDX-License-Identifier: Apache-2.0
import KomadoAPI
import KomadoCore
import SwiftUI

/// The main window (spec 7.2): the sections on the left, the question in the center and its
/// supporting material on the right.
struct InboxView: View {
    @Bindable var model: InboxModel
    let sessions: SessionsModel
    @State private var showsPanel = true

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            let open = model.openCard
            center(open)
                .safeAreaInset(edge: .bottom, spacing: 0) { UndoBanner(model: model) }
                .inspector(isPresented: $showsPanel) {
                    RightPanel(open: open, assets: model.assets, network: model.htmlNetwork)
                        .inspectorColumnWidth(min: 220, ideal: 300)
                }
        }
        .task(id: model.listRevision) { await model.showStored() }
        .focusedSceneValue(\.inbox, model)
        .onChange(of: model.draftsRevision) { model.refreshDrafts() }
        .onChange(of: model.section) { model.selection = nil }
        .sheet(item: $model.sample) { sample in
            TrySample(sample: sample, assets: model.assets, network: model.htmlNetwork)
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            if model.isAway {
                Label("Away", systemImage: "moon").frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
            Picker("Questions to show", selection: $model.section) {
                Text("For you").tag(Inbox.Section.toYou)
                Text("Sent").tag(Inbox.Section.fromYou)
                Text("Decision log").tag(Inbox.Section.decisions)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(8)
            list
            footer
        }
        .navigationSplitViewColumnWidth(min: 240, ideal: 300)
    }

    @ViewBuilder
    private var list: some View {
        switch model.section {
        case .toYou:
            if model.toYou.isEmpty {
                ContentUnavailableView("Nothing for you to decide", systemImage: "checkmark.circle")
            } else {
                List(model.toYou, id: \.id, selection: $model.selection) { QuestionRow(question: $0, showsAsker: true, hasDraft: model.draftIDs.contains($0.id)) }
            }
        case .fromYou:
            List(model.fromYou, id: \.id, selection: $model.selection) { QuestionRow(question: $0, showsAsker: false, hasDraft: false) }
        case .decisions:
            List(model.decisions, id: \.id, selection: $model.selection) { decision in
                VStack(alignment: .leading) {
                    Text(decision.card.title)
                    Text("\(decision.card.thread.title) · \(decision.decidedAt.formatted(.relative(presentation: .named)))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .searchable(text: $model.decisionSearch, prompt: "Search titles and threads")
            .task(id: model.decisionSearch) { await model.searchServer() }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            if model.incomingRequests > 0 {
                Text("\(model.incomingRequests) connection requests").font(.caption)
            }
            if let synced = model.lastSyncedAt {
                Text("Synced \(synced.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
    }

    @ViewBuilder
    private func center(_ open: InboxModel.OpenCard?) -> some View {
        if let open {
            VStack(spacing: 0) {
                ScrollView {
                    if let decision = open.decision {
                        DecisionSummary(decision: decision)
                            .padding([.horizontal, .top], 24)
                    }
                    QuestionCardView(
                        card: open.card,
                        // A past decision shows the option that was chosen and cannot be changed.
                        chosenOptionID: open.decidedOptionID == nil ? $model.chosenOptionID : .constant(open.decidedOptionID)
                    ) { option in
                        model.sample = InboxModel.Sample(questionID: open.questionID, option: option)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(24)
                    // A new card is a new view, so it takes the number keys as soon as it opens.
                    .id(open.questionID)
                    if open.decidedOptionID == nil {
                        ReplyList(model: model, questionID: open.questionID)
                            .padding(.horizontal, 24)
                    }
                }
                if open.answerableVersion != nil {
                    DecisionBar(model: model, open: open)
                }
                if let own = open.ownQuestion {
                    OwnQuestionPanel(model: model, sessions: sessions, question: own).id(own.id)
                }
            }
        } else {
            ContentUnavailableView("Select a question", systemImage: "tray")
        }
    }
}

private struct QuestionRow: View {
    let question: Question
    let showsAsker: Bool
    let hasDraft: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                if question.card.urgency == .blocking {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                        .accessibilityLabel("Blocking")
                }
                Text(question.card.title).lineLimit(1)
                if hasDraft {
                    Spacer()
                    Text("Claude's draft").font(.caption.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.purple.opacity(0.2)))
                }
                if !showsAsker {
                    Spacer()
                    if QuestionHistory.hasInvalidRecipient(question) {
                        InvalidRecipientBadge()
                    } else {
                        StateBadge(state: question.state)
                    }
                }
            }
            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private var detail: String {
        let who = showsAsker ? question.asker.displayName : (question.recipient?.displayName ?? question.card.to)
        let waiting = question.createdAt.formatted(.relative(presentation: .named))
        let thread = [question.card.thread.title, question.card.thread.step].compactMap { $0 }.joined(separator: " · ")
        return "\(who) · \(waiting) · \(thread)"
    }
}

/// Who decided a past question, when, and their note; the card below is as it was then.
private struct DecisionSummary: View {
    let decision: Decision

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Decided by \(decision.decidedBy?.displayName ?? String(localized: "a deleted account")) · \(decision.decidedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption.bold())
            if decision.done == true { Text("Done") }
            if let note = decision.note { Text(note).textSelection(.enabled) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(.green.opacity(0.12)))
    }
}

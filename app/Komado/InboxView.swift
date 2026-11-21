// SPDX-License-Identifier: Apache-2.0
import KomadoAPI
import KomadoCore
import SwiftUI

/// The main window (spec 7.2): the sections on the left, the question in the center and its
/// supporting material on the right.
struct InboxView: View {
    @Bindable var model: InboxModel
    @State private var showsPanel = true

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            center
                .inspector(isPresented: $showsPanel) {
                    RightPanel(
                        questionID: model.selectedQuestion?.id ?? model.selectedDecision?.questionId,
                        card: model.selectedQuestion?.card ?? model.selectedDecision?.card,
                        assets: model.assets,
                        network: model.htmlNetwork
                    )
                        .inspectorColumnWidth(min: 220, ideal: 300)
                }
        }
        .task(id: model.syncRevision) { await model.showStored() }
        .onChange(of: model.section) { model.selection = nil }
        .sheet(item: $model.tryingOption) { option in
            TrySample(
                questionID: (model.selectedQuestion?.id ?? model.selectedDecision?.questionId ?? "") + "-" + option.id,
                option: option,
                assets: model.assets,
                network: model.htmlNetwork
            )
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            if model.isAway {
                Label("Away", systemImage: "moon").frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
            Picker("Section", selection: $model.section) {
                Text("To you").tag(Inbox.Section.toYou)
                Text("From you").tag(Inbox.Section.fromYou)
                Text("Decisions").tag(Inbox.Section.decisions)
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
                List(model.toYou, id: \.id, selection: $model.selection) { QuestionRow(question: $0, showsAsker: true) }
            }
        case .fromYou:
            List(model.fromYou, id: \.id, selection: $model.selection) { QuestionRow(question: $0, showsAsker: false) }
        case .decisions:
            List(model.decisions, id: \.id, selection: $model.selection) { decision in
                VStack(alignment: .leading) {
                    Text(decision.card.title)
                    Text("\(decision.card.thread.title) · \(decision.decidedAt.formatted(.relative(presentation: .named)))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .searchable(text: $model.decisionSearch, prompt: "Title or thread")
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
    private var center: some View {
        if let question = model.selectedQuestion {
            ScrollView {
                QuestionCardView(card: question.card, chosenOptionID: $model.chosenOptionID) { option in
                    model.tryingOption = option
                }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(24)
            }
        } else if let decision = model.selectedDecision {
            ScrollView {
                // The card as it was when decided, with the chosen option marked (spec 7.2).
                QuestionCardView(card: decision.card, chosenOptionID: .constant(decision.optionId)) { option in
                    model.tryingOption = option
                }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(24)
            }
        } else {
            ContentUnavailableView("Select a question", systemImage: "tray")
        }
    }
}

private struct QuestionRow: View {
    let question: Question
    let showsAsker: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                if question.card.urgency == .blocking {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                        .accessibilityLabel("Blocking")
                }
                Text(question.card.title).lineLimit(1)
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


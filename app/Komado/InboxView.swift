// SPDX-License-Identifier: Apache-2.0
import KomadoAPI
import KomadoCore
import SwiftUI

/// The main window (spec 7.2): the boxes and their list on the left, the question in the center,
/// and the explainer or a sample in the preview on the right while one is open.
struct InboxView: View {
    @Bindable var model: InboxModel
    let sessions: SessionsModel
    let consultSession: ConsultSessionModel
    let settings: SettingsNavigator
    @State private var sessionSelection: String?

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            let open = model.showsSessions ? nil : model.openCard
            Group {
                if model.showsSessions {
                    sessionDetail
                } else {
                    center(open)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { UndoBanner(model: model) }
            .inspector(isPresented: Binding(get: { model.preview != nil && open != nil }, set: { if !$0 { model.preview = nil } })) {
                if let open {
                    PreviewPane(open: open, preview: $model.preview, assets: model.assets, network: model.htmlNetwork)
                        .id(open.questionID)
                }
            }
            .toolbar {
                ToolbarItemGroup {
                    Toggle(isOn: Binding(get: { model.isAway }, set: { away in Task { await model.setAway(away) } })) {
                        Label("Away", systemImage: "moon")
                    }
                    .help("Stops notifications on this Mac and tells askers that you are away.")
                    .disabled(model.myUserID == nil)
                    Button {
                        Task { await model.refresh() }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .help("Refresh")
                    Button {
                        model.preview = model.preview == nil ? Self.firstPage(of: open) : nil
                    } label: {
                        Label("Preview", systemImage: "sidebar.right")
                    }
                    .help("Show or hide the explainer and the samples")
                    .disabled(Self.firstPage(of: open) == nil)
                }
            }
        }
        .navigationTitle(title)
        .task(id: model.listRevision) { await model.showStored() }
        .focusedSceneValue(\.inbox, model)
        .onChange(of: model.draftsRevision) { model.refreshDrafts() }
        .onChange(of: model.section) { model.selection = nil }
    }

    /// The window's title is the box shown, as in Mail.
    private var title: String {
        if model.showsSessions { return String(localized: "Sessions") }
        switch model.section {
        case .toYou: return String(localized: "For you")
        case .fromYou: return String(localized: "Sent")
        case .decisions: return String(localized: "Decision log")
        }
    }

    /// The page the preview opens on: the explainer, otherwise the first sample.
    static func firstPage(of open: InboxModel.OpenCard?) -> InboxModel.Preview? {
        guard let card = open?.card else { return nil }
        if card.explainer != nil { return .explainer }
        return card.options?.first { $0.html != nil }.map { .sample(optionID: $0.id) }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                box("For you", systemImage: "tray", count: model.toYou.count, selected: !model.showsSessions && model.section == .toYou) {
                    model.section = .toYou
                }
                box("Sent", systemImage: "paperplane", count: model.needSupplementCount, selected: !model.showsSessions && model.section == .fromYou) {
                    model.section = .fromYou
                }
                box("Decision log", systemImage: "checkmark.seal", count: 0, selected: !model.showsSessions && model.section == .decisions) {
                    model.section = .decisions
                }
                box(
                    "Sessions",
                    systemImage: "terminal",
                    count: sessions.sessions.count { $0.activity == .waitingForConfirmation },
                    selected: model.showsSessions
                ) {
                    model.showsSessions = true
                }
            }
            .padding(8)
            Divider()
            if let filter = model.threadFilter, !model.showsSessions {
                HStack {
                    Label(filter.title, systemImage: "line.3.horizontal.decrease.circle").lineLimit(1)
                    Spacer()
                    Button {
                        model.threadFilter = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Show every thread")
                }
                .font(.callout)
                .padding(.horizontal, 12).padding(.vertical, 6)
            }
            // The list takes the rest of the column, so an empty one keeps the boxes at the top
            // and its message in the middle of the list's own space.
            Group {
                if model.showsSessions {
                    SessionList(model: sessions, selection: $sessionSelection)
                } else {
                    list
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .navigationSplitViewColumnWidth(min: 260, ideal: 300)
    }

    /// One of the four boxes, a row like the top of Mail's sidebar.
    private func box(_ title: LocalizedStringKey, systemImage: String, count: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer()
                if count > 0 {
                    Text(verbatim: "\(count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.accentColor.opacity(0.18) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var list: some View {
        switch model.section {
        case .toYou:
            if model.shownToYou.isEmpty {
                ContentUnavailableView("Nothing for you to decide", systemImage: "checkmark.circle")
            } else {
                List(model.shownToYou, id: \.id, selection: $model.selection) { QuestionRow(question: $0, showsAsker: true, hasDraft: model.draftIDs.contains($0.id)) }
            }
        case .fromYou:
            if model.shownFromYou.isEmpty {
                ContentUnavailableView(
                    "No questions sent",
                    systemImage: "paperplane",
                    description: Text("When Claude Code needs a decision while you work, it asks from here.")
                )
            } else {
                List(model.shownFromYou, id: \.id, selection: $model.selection) { QuestionRow(question: $0, showsAsker: false, hasDraft: false) }
            }
        case .decisions:
            List(model.shownDecisions, id: \.id, selection: $model.selection) { DecisionRow(decision: $0) }
                .searchable(text: $model.decisionSearch, prompt: "Search titles and threads")
                .task(id: model.decisionSearch) { await model.searchServer() }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if model.incomingRequests > 0 {
                Button("\(model.incomingRequests) connection requests") { settings.open(.connections) }
                    .buttonStyle(.link)
            }
            switch consultSession.state {
            case .running(let expires):
                Label("Consult session: watching until \(expires.formatted(date: .abbreviated, time: .shortened))", systemImage: "eye")
                    .foregroundStyle(.secondary)
            case .stopped:
                Button("Consult session stopped: reopen…") { settings.open(.claudeCode) }
                    .buttonStyle(.link)
            case .notOpened:
                EmptyView()
            }
            if let synced = model.lastSyncedAt {
                Text("Synced \(synced.formatted(.relative(presentation: .named)))").foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
    }

    @ViewBuilder
    private var sessionDetail: some View {
        if let session = sessions.sessions.first(where: { $0.id == sessionSelection }) {
            SessionDetail(
                session: session,
                questions: model.fromYou.filter { $0.sessionId != nil && $0.sessionId == session.sessionID }
            ) { question in
                model.section = .fromYou
                model.selection = question.id
            }
        } else {
            ContentUnavailableView("Select a session", systemImage: "terminal")
        }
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
                    if let question = open.question {
                        QuestionMeta(question: question, mine: open.ownQuestion != nil) {
                            model.threadFilter = InboxModel.ThreadFilter(id: question.threadId, title: question.card.thread.title)
                        }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding([.horizontal, .top], 24)
                    }
                    QuestionCardView(
                        card: open.card,
                        // A past decision shows the option that was chosen and cannot be changed.
                        chosenOptionID: open.decidedOptionID == nil ? $model.chosenOptionID : .constant(open.decidedOptionID),
                        previewingOptionID: {
                            if case .sample(let optionID) = model.preview { return optionID }
                            return nil
                        }()
                    ) { option in
                        model.preview = .sample(optionID: option.id)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.top, open.question == nil ? 24 : 8)
                    .padding(.bottom, 24)
                    SupportingMaterial(card: open.card, assets: model.assets)
                        .padding([.horizontal, .bottom], 24)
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
                if question.card.kind == .task {
                    Text("Task request").font(.caption).foregroundStyle(.secondary)
                }
                if hasDraft {
                    Spacer()
                    // Where it came from, not a state: a Claude mark rather than a state badge.
                    Label("Claude's draft", systemImage: "sparkles").font(.caption).foregroundStyle(.purple)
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

/// Who asked whom, how long it has waited, its thread and how urgent it is (spec 7.2).
private struct QuestionMeta: View {
    let question: Question
    let mine: Bool
    let filterThread: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if question.card.urgency == .blocking {
                Label("Blocking", systemImage: "exclamationmark.circle.fill").foregroundStyle(.orange)
            }
            if question.card.kind == .task {
                Text("Task request").font(.caption.bold())
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(.quaternary))
            }
            Text(line).foregroundStyle(.secondary).textSelection(.enabled)
            Text(verbatim: "·").foregroundStyle(.secondary)
            // The thread leads to its other questions and decisions (spec 7.2).
            Button(thread, action: filterThread)
                .buttonStyle(.link)
                .help("Show only this thread")
        }
        .font(.callout)
    }

    private var line: String {
        let person = mine
            ? String(localized: "To \(question.recipient.map { "\($0.displayName) \($0.handle)" } ?? question.card.to)")
            : String(localized: "From \(question.asker.displayName) \(question.asker.handle)")
        let waiting = question.createdAt.formatted(.relative(presentation: .named))
        return [person, waiting].joined(separator: " · ")
    }

    private var thread: String {
        [question.card.thread.title, question.card.thread.step].compactMap { $0 }.joined(separator: " ")
    }
}

/// A past decision in the Decision log: what was chosen, by whom and when.
private struct DecisionRow: View {
    let decision: Decision

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(decision.card.title).lineLimit(1)
            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private var detail: String {
        let chosen = decision.optionId.flatMap { id in decision.card.options?.first { $0.id == id } }
            .map { String(localized: "Decided on \($0.id): \($0.label)") }
        let who = decision.decidedBy?.displayName ?? String(localized: "a deleted account")
        return [chosen, who, decision.decidedAt.formatted(.relative(presentation: .named)), decision.card.thread.title]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

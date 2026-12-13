// SPDX-License-Identifier: Apache-2.0
import KomadoAPI
import KomadoCore
import SwiftUI

/// The main window (spec 7.2): the boxes and their list on the left, the question in the center,
/// and the explainer or a sample in the preview on the right while one is open.
struct InboxView: View {
    @Bindable var model: InboxModel
    let account: AccountModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if account.step == .done {
            boxes
        } else {
            notReady
        }
    }

    /// Until someone is signed in with an ID, the boxes would only look empty, so the window says
    /// what is missing and opens the first-run window to do it (spec 7.1).
    @ViewBuilder
    private var notReady: some View {
        switch account.step {
        case .checking:
            ProgressView()
        case .unreachable:
            ContentUnavailableView {
                Label("The komado server cannot be reached", systemImage: "wifi.exclamationmark")
            } actions: {
                Button("Try again") { Task { await account.refreshStep() } }
            }
        case .setUp:
            ContentUnavailableView {
                Label("Choose your ID", systemImage: "person.crop.circle")
            } description: {
                Text("Others see you by this ID and send you questions to it. It cannot be changed later.")
            } actions: {
                Button("Choose your ID…") { openWindow.inFront(id: "welcome") }
                    .buttonStyle(.borderedProminent)
            }
        case .terms, .signIn, .done:
            ContentUnavailableView {
                Label("You are not signed in", systemImage: "person.crop.circle")
            } description: {
                Text("Sign in to see the questions waiting for you.")
            } actions: {
                Button("Sign in…") { openWindow.inFront(id: "welcome") }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private var boxes: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            let open = model.openCard
            center(open)
            .safeAreaInset(edge: .bottom, spacing: 0) { RefusalBanner(inbox: model) }
            .inspector(isPresented: Binding(get: { model.preview != nil && open != nil }, set: { if !$0 { model.preview = nil } })) {
                if let open {
                    PreviewPane(open: open, preview: $model.preview, assets: model.assets, network: model.htmlNetwork)
                        .id(open.questionID)
                }
            }
            .toolbar {
                ToolbarItemGroup {
                    Button {
                        Task { await model.refresh() }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .help("Refresh")
                    Button {
                        model.preview = model.preview == nil ? open?.previewPages.first : nil
                    } label: {
                        Label("Preview", systemImage: "sidebar.right")
                    }
                    .help("Show or hide the explainer and the samples")
                    .disabled(open?.previewPages.isEmpty ?? true)
                }
            }
        }
        .navigationTitle(title)
        .task(id: model.listRevision) { await model.showStored() }
        .focusedSceneValue(\.inbox, model)
    }

    /// The window's title is the box shown, as in Mail.
    private var title: String { Self.title(model.section) }

    private static func title(_ box: Inbox.Section) -> String {
        switch box {
        case .toYou: String(localized: "For you")
        case .fromYou: String(localized: "Sent")
        case .decisions: String(localized: "Decision log")
        }
    }

    private static func icon(_ box: Inbox.Section) -> String {
        switch box {
        case .toYou: "tray"
        case .fromYou: "paperplane"
        case .decisions: "checkmark.seal"
        }
    }

    /// What needs the user in each box: questions waiting and sent questions that need a supplement.
    private func count(_ box: Inbox.Section) -> Int {
        switch box {
        case .toYou: model.toYou.count
        case .fromYou: model.needSupplementCount
        case .decisions: 0
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                ForEach(Inbox.Section.allCases, id: \.self) { box in
                    boxRow(box)
                }
            }
            .padding(8)
            Divider()
            if let filter = model.threadFilter {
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
            list
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Room between the divider above and the first row's selection.
            .contentMargins(.top, 6, for: .scrollContent)
            footer
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .navigationSplitViewColumnWidth(min: 260, ideal: 300)
    }

    /// One of the three boxes, a row like the top of Mail's sidebar.
    private func boxRow(_ box: Inbox.Section) -> some View {
        let selected = model.section == box
        let count = count(box)
        return Button {
            model.section = box
        } label: {
            HStack {
                Label(Self.title(box), systemImage: Self.icon(box))
                Spacer()
                if count > 0 {
                    Text(verbatim: "\(count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            // The sidebar is translucent: a neutral system fill, as a tinted token reads as a color there.
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? AnyShapeStyle(.fill.secondary) : AnyShapeStyle(Color.clear)))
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
                ContentUnavailableView(
                    "Nothing for you to decide",
                    systemImage: "checkmark.circle",
                    description: Text("When a question arrives, the window in the menu bar gets a dot.")
                )
            } else {
                List(model.shownToYou, id: \.id, selection: $model.selection) { QuestionRow(question: $0, showsAsker: true) }
            }
        case .fromYou:
            if model.shownFromYou.isEmpty {
                ContentUnavailableView(
                    "No questions sent",
                    systemImage: "paperplane",
                    description: Text("When Claude Code needs a decision while you work, it asks from here.")
                )
            } else {
                List(model.shownFromYou, id: \.id, selection: $model.selection) { QuestionRow(question: $0, showsAsker: false) }
            }
        case .decisions:
            List(model.shownDecisions, id: \.id, selection: $model.selection) { DecisionRow(decision: $0) }
                .overlay {
                    if model.shownDecisions.isEmpty {
                        if model.decisionSearch.isEmpty {
                            ContentUnavailableView(
                                "No decisions yet",
                                systemImage: "checkmark.seal",
                                description: Text("Decisions on questions you asked or answered are kept here.")
                            )
                        } else {
                            ContentUnavailableView.search(text: model.decisionSearch)
                        }
                    }
                }
                .searchable(text: $model.decisionSearch, prompt: "Search titles and threads")
                .task(id: model.decisionSearch) { await model.searchServer() }
                .safeAreaInset(edge: .top) {
                    if model.searchLimited {
                        NoticeBand(
                            tone: .warning,
                            message: String(localized: "Too many searches in the last hour. Only decisions on this Mac are shown; try again later.")
                        )
                        .font(.caption)
                        .padding(8)
                    }
                }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let synced = model.lastSyncedAt {
                Text("Synced \(synced.formatted(.relative(presentation: .named)))").foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
    }

    @ViewBuilder
    private func center(_ open: InboxModel.OpenCard?) -> some View {
        if let open {
            VStack(spacing: 0) {
                ScrollView {
                    if let decision = open.decision {
                        DecisionRecord(decision: decision)
                            .padding([.horizontal, .top], 24)
                    }
                    if let question = open.question {
                        HStack(alignment: .firstTextBaseline) {
                            QuestionMeta(question: question, mine: open.ownQuestion != nil) {
                                model.threadFilter = InboxModel.ThreadFilter(id: question.threadId, title: question.card.thread.title)
                            }
                            Spacer()
                            if let copyable = model.copyableQuestion {
                                CopyForClaudeButton(inbox: model, question: copyable).buttonStyle(.borderless)
                            }
                        }
                        .padding([.horizontal, .top], 24)
                    }
                    QuestionCardView(
                        card: open.card,
                        // A past decision shows the option that was chosen and cannot be changed.
                        chosenOptionID: open.decidedOptionID == nil ? $model.chosenOptionID : .constant(open.decidedOptionID),
                        previewingOptionID: model.previewingOptionID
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
                    OwnQuestionPanel(model: model, question: own).id(own.id)
                }
            }
        } else {
            ContentUnavailableView(
                "Select a question",
                systemImage: "tray",
                description: Text("Choose one in the list on the left.")
            )
        }
    }
}

/// A question in a list, the same in the main window and the menu bar popover.
struct QuestionRow: View {
    let question: Question
    let showsAsker: Bool
    var showsSummary = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                if question.card.urgency.known == .blocking {
                    BlockingBadge()
                }
                Text(question.card.title).lineLimit(1)
                if question.card.kind.known == .task {
                    Badge(title: String(localized: "Task request"))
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
            if showsSummary {
                Text(question.card.summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private var detail: String {
        let who = showsAsker ? question.asker.displayName : (question.recipient?.displayName ?? question.card.to)
        return [who, question.waitingText, question.threadText].joined(separator: " · ")
    }
}

/// What was decided on a past question, by whom and when, and the note; the card below is as it was
/// then (design: DecisionRecord). Only the heading is green; the surface stays neutral.
private struct DecisionRecord: View {
    let decision: Decision

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(heading, systemImage: "checkmark")
                .font(.callout.weight(.semibold))
                .foregroundStyle(Color.textSuccess)
            Text("Decided by \(decision.decidedBy?.displayName ?? String(localized: "a deleted account")) · \(decision.decidedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let note = decision.note { Text(note).font(.callout).textSelection(.enabled) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.bgSecondary, in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.borderPrimary))
    }

    private var heading: String {
        if let option = decision.optionId.flatMap({ id in decision.card.options?.first { $0.id == id } }) {
            return String(localized: "Decided on \(option.id): \(option.label)")
        }
        return decision.done == true ? String(localized: "Done") : String(localized: "Decided")
    }
}

/// Who asked whom, how long it has waited, its thread and how urgent it is (spec 7.2).
private struct QuestionMeta: View {
    let question: Question
    let mine: Bool
    let filterThread: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if question.card.urgency.known == .blocking {
                BlockingBadge()
            }
            if question.card.kind.known == .task {
                Badge(title: String(localized: "Task request"))
            }
            Text(line).foregroundStyle(.secondary).textSelection(.enabled)
            Text(verbatim: "·").foregroundStyle(.secondary)
            // The thread leads to its other questions and decisions (spec 7.2).
            Button(question.threadText, action: filterThread)
                .buttonStyle(.link)
                .help("Show only this thread")
        }
        .font(.callout)
    }

    private var line: String {
        let person = mine
            ? String(localized: "To \(question.recipient.map { "\($0.displayName) \($0.handle)" } ?? question.card.to)")
            : String(localized: "From \(question.asker.displayName) \(question.asker.handle)")
        return [person, question.waitingText].joined(separator: " · ")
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

// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore

/// The inbox window's lists, reread from the store after each sync round (spec 7.2).
@MainActor
@Observable
final class InboxModel {
    /// The card in the center: an open question, or a past decision as it was decided.
    struct OpenCard {
        let questionID: String
        let card: Components.Schemas.QuestionCard
        let decidedOptionID: String?
        /// The version to answer, for a question waiting for this user; nil when there is nothing to decide.
        var answerableVersion: Int? = nil
        /// The user's own question, with its state, history and cancel.
        var ownQuestion: Question? = nil
        var state: Components.Schemas.QuestionState? = nil
        /// For a past decision: who decided, when, and the note (spec 7.2).
        var decision: Decision? = nil
        /// The question itself, for who asked whom and when; absent for a decision found only on the server.
        var question: Question? = nil

        /// The pages the preview can show: the explainer first, then the samples in option order.
        var previewPages: [Preview] {
            (card.explainer == nil ? [] : [.explainer])
                + (card.options ?? []).filter { $0.html != nil }.map { .sample(optionID: $0.id) }
        }
    }

    /// What the preview at the right shows: the explainer page or an option's HTML sample (spec 7.2).
    enum Preview: Hashable {
        case explainer
        case sample(optionID: String)
    }

    private let account: AccountModel
    /// The sidebar's four boxes: three of questions and Claude Code's sessions (D-111).
    enum Box: CaseIterable {
        case toYou, fromYou, decisions, sessions
    }

    /// The box shown; another box starts with nothing selected.
    var box: Box = .toYou {
        didSet { if box != oldValue { selection = nil } }
    }

    /// The box of questions shown, for the code that only deals with questions.
    var section: Inbox.Section {
        get {
            switch box {
            case .fromYou: .fromYou
            case .decisions: .decisions
            case .toYou, .sessions: .toYou
            }
        }
        set {
            box = switch newValue {
            case .toYou: .toYou
            case .fromYou: .fromYou
            case .decisions: .decisions
            }
        }
    }
    /// A thread chosen from a card, to see only its questions and decisions in the boxes.
    var threadFilter: ThreadFilter?

    struct ThreadFilter: Equatable {
        let id: String
        let title: String
    }
    /// Changing the selection drops what belonged to the previous card.
    var selection: String? {
        didSet {
            guard selection != oldValue else { return }
            chosenOptionID = nil
            note = ""
            editedDraft = nil
            isAskingForClarification = false
            isForwarding = false
            // The asker's explainer opens with its question; samples open when asked for.
            preview = openCard?.previewPages.first == .explainer ? .explainer : nil
            showDraft()
        }
    }
    /// The question whose draft the user chose to edit; its draft does not fill the bar again.
    private var editedDraft: String?
    /// Questions with an answer Claude drafted (spec 7.1).
    private(set) var draftIDs: Set<String> = []
    /// Claude's draft in the decision bar, until the user edits, sends or discards it (spec 7.1).
    private(set) var shownDraft: AnswerDraft?
    /// Changes when Claude saves a draft.
    var draftsRevision: Int { account.draftsChanged }
    /// The option chosen on the open card, which the decision bar sends.
    var chosenOptionID: String?
    /// Open only while there is a page to show; the asker's explainer opens with its question.
    var preview: Preview?
    var note = ""
    /// The decision bar shows a clarification request in place of the decision while this is on.
    var isAskingForClarification = false
    var isForwarding = false
    /// Shown when an answer could not be saved on this Mac.
    private(set) var saveWarning: String?
    var submitted: AccountModel.UndoableAnswer? { account.undoable.last }
    var decisionSearch = "" {
        didSet { refreshDecisions() }
    }
    private(set) var toYou: [Question] = []
    private(set) var fromYou: [Question] = []
    /// Newest first; only the search filters it between syncs.
    private(set) var allDecisions: [Decision] = []
    private(set) var incomingRequests = 0
    private var questionsByID: [String: Question] = [:]
    private var decisionsByID: [String: Decision] = [:]

    init(account: AccountModel) {
        self.account = account
    }

    var syncRevision: Int { account.syncRevision }
    /// Changes when an answer is made, undone or starts sending, so the list leaves it out at once.
    var listRevision: [Int] { [account.syncRevision, account.undoable.count] }
    var lastSyncedAt: Date? { account.lastSyncedAt }
    var isAway: Bool { account.me?.away ?? false }

    func setAway(_ away: Bool) async {
        await account.setAway(away)
    }
    var myUserID: String? { account.me?.userId }
    var assets: AssetLoader { account.assets }
    var htmlNetwork: HTMLNetwork { account.htmlNetwork }

    /// Decisions found on the server for the current search, beyond what this Mac has synced; kept
    /// apart from the synced ones.
    private(set) var foundOnServer: [Decision] = [] {
        didSet { refreshDecisions() }
    }
    /// The Decisions list: synced matches and server matches, each once, newest first.
    private(set) var decisions: [Decision] = []

    private func refreshDecisions() {
        decisions = Inbox.merged(Inbox.search(allDecisions, matching: decisionSearch), foundOnServer)
    }

    /// Looks the search up on the server too, so decisions older than the synced history are found.
    func searchServer() async {
        // Results for the earlier text go at once, so they never mix with the new search.
        foundOnServer = []
        let text = decisionSearch.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        // Typing goes on while this waits; a newer search cancels this one.
        do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
        do {
            let found = try await questions.searchDecisions(text)
            if !Task.isCancelled { foundOnServer = found }
        } catch where KomadoSession.requiresSignIn(error) {
            await account.sessionExpired()
        } catch {
            // The synced matches still show; the server's are only extra.
        }
    }

    var openCard: OpenCard? {
        guard let selection else { return nil }
        if let question = questionsByID[selection] {
            let waitingForMe = toYou.contains { $0.id == question.id }
            return OpenCard(
                questionID: question.id,
                card: question.card,
                decidedOptionID: nil,
                answerableVersion: waitingForMe ? Int(question.version) : nil,
                ownQuestion: question.asker.userId == account.me?.userId ? question : nil,
                state: question.state,
                question: question
            )
        }
        if let decision = decisionsByID[selection] ?? foundOnServer.first(where: { $0.id == selection }) {
            return OpenCard(
                questionID: decision.questionId,
                card: decision.card,
                decidedOptionID: decision.optionId,
                decision: decision
            )
        }
        return nil
    }

    func showStored() async {
        guard let me = account.me?.userId else {
            // Signed out: nothing from the previous sign-in stays on screen.
            (toYou, fromYou, allDecisions, incomingRequests) = ([], [], [], 0)
            (questionsByID, decisionsByID, selection) = ([:], [:], nil)
            foundOnServer = []
            draftIDs = []
            return
        }
        let questions = await account.store.questions()
        // An answer still waiting to be sent counts as made: the question leaves the list at once
        // and comes back only when it is undone or refused (spec 7.1).
        let pending = await account.answers?.pendingIDs ?? []
        toYou = Inbox.toYou(questions, me: me).filter { !pending.contains($0.id) }
        fromYou = Inbox.fromYou(questions, me: me)
        // A question can be in both lists when its asker and recipient are the same user.
        questionsByID = Dictionary((toYou + fromYou).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        allDecisions = Inbox.decisions(await account.store.decisions())
        decisionsByID = Dictionary(allDecisions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        refreshDecisions()
        incomingRequests = await account.store.connections().count { $0.state == .incoming }
        refreshDrafts()
    }

    /// Reads which questions have a draft; one that arrives for the open card, still untouched,
    /// fills the decision bar. A draft for a question no longer waiting, or changed since it was
    /// drafted, is dropped.
    func refreshDrafts() {
        if let drafts = account.claudeDrafts {
            try? drafts.removeAll { draft in
                guard let question = questionsByID[draft.questionID] else { return false }
                return !toYou.contains { $0.id == question.id } || Int(question.version) != draft.version
            }
        }
        draftIDs = Set((account.claudeDrafts?.all() ?? []).map(\.questionID))
        if shownDraft == nil, chosenOptionID == nil, note.isEmpty { showDraft() }
    }

    /// Whether Claude's draft for this card is in the bar, and still as Claude wrote it.
    func isShowingDraft(for questionID: String, unchanged: Bool = false) -> Bool {
        guard let shownDraft, shownDraft.questionID == questionID else { return false }
        return !unchanged || (shownDraft.optionID == chosenOptionID && (shownDraft.note ?? "") == note)
    }

    private func showDraft() {
        guard let selection, selection != editedDraft, let draft = account.claudeDrafts?.draft(for: selection) else {
            shownDraft = nil
            return
        }
        shownDraft = draft
        chosenOptionID = draft.optionID
        note = draft.note ?? ""
    }

    /// Keeps the draft's content in the bar for the user to change; what is sent is theirs.
    func editDraft() {
        editedDraft = shownDraft?.questionID
        shownDraft = nil
    }

    func discardDraft() {
        guard let draft = shownDraft else { return }
        try? account.claudeDrafts?.remove(draft.questionID)
        (shownDraft, chosenOptionID, note) = (nil, nil, "")
        refreshDrafts()
    }

    var refusal: (draft: AnswerDraft, refusal: AnswerRefusal)? { account.refusedAnswer }

    func dismissRefusal() {
        account.refusedAnswer = nil
    }

    /// Opens the question an answer was refused for, to look at it again.
    func openRefused() {
        guard let refused = account.refusedAnswer else { return }
        account.refusedAnswer = nil
        section = .toYou
        selection = refused.draft.questionID
    }

    func draft(for open: OpenCard) -> AnswerDraft? {
        guard let version = open.answerableVersion else { return nil }
        // Claude's draft sent as it is keeps its route; anything the user changed is their own answer.
        return AnswerDraft(
            questionID: open.questionID,
            version: version,
            card: open.card,
            optionID: chosenOptionID,
            note: note,
            via: isShowingDraft(for: open.questionID, unchanged: true) ? .claudeDraft : .app
        )
    }

    /// Queues the answer behind the undo window and opens the next question waiting (spec 7.2).
    func decide(_ open: OpenCard) async {
        guard let draft = draft(for: open), let answers = account.answers else { return }
        account.refusedAnswer = nil
        let saved = await answers.submit(draft)
        try? account.claudeDrafts?.remove(draft.questionID)
        shownDraft = nil
        refreshDrafts()
        saveWarning = saved ? nil : String(localized: "This answer could not be saved on this Mac. Keep komado open until it is sent.")
        account.holdForUndo(draft, label: AnswerDraft.buttonLabel(card: open.card, optionID: draft.optionID))
        await showStored()
        selection = toYou.first?.id
        await account.updateUnansweredCount()
    }

    /// Takes the answer back and reopens its question with what was entered.
    func undo() async {
        guard let submitted else { return }
        // Too late when sending has already begun; the bar just goes away.
        guard await account.undoAnswer(submitted.draft.questionID) else { return }
        await showStored()
        section = .toYou
        selection = submitted.draft.questionID
        chosenOptionID = submitted.draft.optionID
        note = submitted.draft.note ?? ""
    }

    private var questions: QuestionsService { QuestionsService(client: account.session.client) }

    func history(of question: Question) async -> [QuestionHistory.Entry] {
        do {
            return QuestionHistory.entries(of: try await questions.detail(question.id))
        } catch where KomadoSession.requiresSignIn(error) {
            await account.sessionExpired()
            return []
        } catch {
            return []
        }
    }

    /// Cancels the user's own question; the list follows at the next sync.
    func cancel(_ question: Question) async throws {
        do {
            try await questions.cancel(question)
        } catch where KomadoSession.requiresSignIn(error) {
            await account.sessionExpired()
            throw error
        }
        try? await account.sync?.syncNow()
    }

    /// A question the user asked to see from elsewhere, such as a notification; the menu bar opens
    /// the inbox window for it.
    private(set) var revealRequest = 0

    func reveal(_ questionID: String, in section: Inbox.Section = .toYou) {
        self.section = section
        selection = questionID
        revealRequest += 1
    }

    /// Brings the main window forward as it was, for the Dock icon.
    func showWindow() {
        revealRequest += 1
    }

    /// Syncs now rather than at the next round.
    func refresh() async {
        try? await account.sync?.syncNow()
    }

    /// Whether the open card can be decided as it is: an option chosen or an answer written.
    var canDecide: Bool { openCard.flatMap(draft(for:)) != nil }
    /// Only an open question still waiting for this user can be put on hold for a clarification,
    /// and only a question still waiting for this user can be forwarded (spec 4).
    var canAskForClarification: Bool { openCard?.answerableVersion != nil && openCard?.state == .open }
    var canForward: Bool { openCard?.answerableVersion != nil }

    /// The box's list as shown: all of it, or only the chosen thread.
    var shownToYou: [Question] { toYou.filter(inThread) }
    var shownFromYou: [Question] { fromYou.filter(inThread) }
    var shownDecisions: [Decision] {
        guard let threadFilter else { return decisions }
        return decisions.filter { $0.card.thread.id == threadFilter.id || questionsByID[$0.questionId]?.threadId == threadFilter.id }
    }

    private func inThread(_ question: Question) -> Bool {
        threadFilter.map { question.threadId == $0.id } ?? true
    }

    /// Sent questions whose recipient asked for clarification, waiting for the user's supplement.
    var needSupplementCount: Int { fromYou.count { $0.state == .clarifying } }

    func showSessions() {
        box = .sessions
        revealRequest += 1
    }

    /// The option whose sample is in the preview, if any.
    var previewingOptionID: String? {
        if case .sample(let optionID) = preview { return optionID }
        return nil
    }

    /// The decision bar's button: Claude's draft as it is, or the option and kind being decided.
    func decideLabel(for open: OpenCard) -> String {
        isShowingDraft(for: open.questionID, unchanged: true)
            ? String(localized: "Send as is")
            : AnswerDraft.buttonLabel(card: open.card, optionID: chosenOptionID)
    }

    func selectNext() { moveSelection(by: 1) }
    func selectPrevious() { moveSelection(by: -1) }

    private func moveSelection(by step: Int) {
        let ids: [String] =
            switch box {
            case .toYou: shownToYou.map(\.id)
            case .fromYou: shownFromYou.map(\.id)
            case .decisions: shownDecisions.map(\.id)
            case .sessions: []
            }
        guard !ids.isEmpty else { return }
        guard let current = selection, let index = ids.firstIndex(of: current) else {
            selection = step > 0 ? ids.first : ids.last
            return
        }
        selection = ids[min(max(index + step, 0), ids.count - 1)]
    }

    /// The clarification requests and supplements on a question, as synced.
    func replies(for questionID: String) async -> [Components.Schemas.Reply] {
        await account.store.replies(for: questionID)
    }

    /// Sends a clarification request (as the recipient) or a supplement (as the asker); nil when it
    /// went through, otherwise why not.
    func reply(to questionID: String, body: String) async -> String? {
        guard let question = questionsByID[questionID] else { return Self.gone }
        return await failureMessage {
            _ = try await self.questions.reply(to: question, body: body)
            self.account.syncSoon()
        }
    }

    /// Connections a received question can be forwarded to: connected, and not its asker (spec 6.3).
    func forwardTargets(for questionID: String) async -> [Components.Schemas.UserSummary] {
        let asker = questionsByID[questionID]?.asker.userId
        return Inbox.connectedPeople(await account.store.connections(), excluding: Set([asker].compactMap { $0 }))
    }

    /// Forwards the question; nil when it went through, otherwise why not.
    func forward(_ questionID: String, to handle: String) async -> String? {
        guard let question = questionsByID[questionID] else { return Self.gone }
        return await failureMessage {
            try await self.questions.forward(question, to: handle)
            self.selection = nil
            self.account.syncSoon()
        }
    }

    /// Connections a question of the user's can be resent to, most likely first (spec 8.2).
    func resendTargets(for question: Question) async -> [Components.Schemas.UserSummary] {
        let people = Inbox.connectedPeople(
            await account.store.connections(),
            excluding: Set([question.recipient?.userId].compactMap { $0 })
        )
        guard let me = account.me?.userId else { return people }
        let sent = await account.store.questions().filter { $0.asker.userId == me }
        let ranked = RecipientSuggestions.rank(
            threadID: question.threadId, topic: nil, audience: [:], sent: sent,
            favorites: account.favorites?.userIDs ?? [], connections: people, now: Date()
        )
        return ranked + people.filter { person in !ranked.contains { $0.userId == person.userId } }
    }

    /// Sends the question again to someone else (D-078); nil when it went through.
    func resend(_ question: Question, to handle: String) async -> String? {
        let decision = await account.store.decision(for: question.id)
        return await failureMessage(refusal: \.cancelMessage) {
            let sent = try await self.questions.resend(question, decision: decision, to: handle)
            await self.account.store.remember(sent)
            self.account.syncSoon()
            self.section = .fromYou
            self.selection = sent.id
        }
    }

    private static let gone = String(localized: "This question is no longer there.")

    /// Runs an action and says why it failed, in the user's words; nil when it went through or when
    /// the session expired, which sends the user to sign in.
    private func failureMessage(
        refusal wording: KeyPath<AnswerRefusal, String> = \.message,
        _ action: () async throws -> Void
    ) async -> String? {
        do {
            try await action()
            return nil
        } catch QuestionsService.Failure.refused(let refusal) {
            return refusal[keyPath: wording]
        } catch QuestionsService.Failure.recipientRefused {
            return String(localized: "This person cannot take the question.")
        } catch QuestionsService.Failure.invalidCard(let reason) {
            return String(localized: "The question was not accepted: \(reason)")
        } catch QuestionsService.Failure.cancelledNotResent {
            return String(localized: "The original was cancelled, but the new question could not be sent. Try again.")
        } catch QuestionsService.Failure.gone {
            return Self.gone
        } catch where KomadoSession.requiresSignIn(error) {
            await account.sessionExpired()
            return nil
        } catch {
            return String(localized: "It could not be sent. Try again.")
        }
    }
}

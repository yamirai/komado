// SPDX-License-Identifier: Apache-2.0
import AppKit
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
    /// The box shown in the sidebar (D-118); another box starts with nothing selected.
    var section: Inbox.Section = .toYou {
        didSet { if section != oldValue { selection = nil } }
    }
    /// A thread chosen from a card, to see only its questions and decisions in the boxes.
    var threadFilter: ThreadFilter?

    struct ThreadFilter: Equatable {
        let id: String
        let title: String
    }
    /// Changing the selection keeps the option and note entered on the previous card, until it is
    /// decided, and brings back those of the next.
    var selection: String? {
        didSet {
            guard selection != oldValue else { return }
            if let oldValue {
                entered[oldValue] = chosenOptionID == nil && note.isEmpty ? nil : Entered(optionID: chosenOptionID, note: note)
            }
            let kept = selection.flatMap { entered[$0] }
            chosenOptionID = kept?.optionID
            note = kept?.note ?? ""
            isAskingForClarification = false
            // The asker's explainer opens with its question; samples open when asked for.
            preview = openCard?.previewPages.first == .explainer ? .explainer : nil
        }
    }
    /// The option chosen on the open card, which the decision bar sends.
    var chosenOptionID: String?
    /// Open only while there is a page to show; the asker's explainer opens with its question.
    var preview: Preview?
    var note = ""
    /// What was entered on cards not open now, by question ID; kept in memory only.
    private struct Entered {
        let optionID: String?
        let note: String
    }
    private var entered: [String: Entered] = [:]
    /// The decision bar shows a clarification request in place of the decision while this is on.
    var isAskingForClarification = false
    var decisionSearch = "" {
        didSet { refreshDecisions() }
    }
    private(set) var toYou: [Question] = []
    private(set) var fromYou: [Question] = []
    /// Newest first; only the search filters it between syncs.
    private(set) var allDecisions: [Decision] = []
    private var questionsByID: [String: Question] = [:]
    private var decisionsByID: [String: Decision] = [:]

    init(account: AccountModel) {
        self.account = account
    }

    var syncRevision: Int { account.syncRevision }
    /// Changes when an answer starts or stops sending, so the list leaves it out at once.
    var listRevision: [Int] { [account.syncRevision, account.sending.count] }
    var lastSyncedAt: Date? { account.lastSyncedAt }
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

    /// The server refused the last search for too many in an hour (D-123); only synced matches show.
    private(set) var searchLimited = false

    /// Looks the search up on the server too, so decisions older than the synced history are found.
    func searchServer() async {
        // Results for the earlier text go at once, so they never mix with the new search.
        foundOnServer = []
        searchLimited = false
        let text = decisionSearch.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        // Typing goes on while this waits; a newer search cancels this one.
        do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
        do {
            let found = try await questions.searchDecisions(text)
            if !Task.isCancelled { foundOnServer = found }
        } catch where KomadoSession.requiresSignIn(error) {
            await account.signedOut()
        } catch QuestionsService.Failure.rateLimited {
            searchLimited = !Task.isCancelled
        } catch {
            // The synced matches still show; the server's are only extra.
        }
    }

    var openCard: OpenCard? { card(for: selection) }

    /// The card of a question or decision, whether or not it is the one selected in the main window.
    func card(for id: String?) -> OpenCard? {
        guard let selection = id else { return nil }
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
            (toYou, fromYou, allDecisions) = ([], [], [])
            (questionsByID, decisionsByID, selection) = ([:], [:], nil)
            entered = [:]
            foundOnServer = []
            unsent = nil
            return
        }
        let questions = await account.store.questions()
        // An answer on its way counts as made: the question leaves the list at once and comes
        // back only when the server does not take it (spec 7.2).
        toYou = Inbox.toYou(questions, me: me).filter { !account.sending.contains($0.id) }
        fromYou = Inbox.fromYou(questions, me: me)
        // A question can be in both lists when its asker and recipient are the same user.
        questionsByID = Dictionary((toYou + fromYou).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        allDecisions = Inbox.decisions(await account.store.decisions())
        decisionsByID = Dictionary(allDecisions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        refreshDecisions()
    }

    /// An answer decided in the app that the server did not take, with why, until the next decision
    /// or until dismissed. Claude is told about its own answers instead.
    struct UnsentAnswer {
        let answer: AnswerSubmission
        let message: String
        /// The question is still waiting, so it can be opened with what was entered.
        let canDecideAgain: Bool
    }

    private(set) var unsent: UnsentAnswer?

    func dismissUnsent() {
        unsent = nil
    }

    /// Opens the question an answer was not taken for, with what was entered, to decide again.
    func openUnsent() {
        guard let unsent else { return }
        self.unsent = nil
        section = .toYou
        selection = unsent.answer.questionID
        chosenOptionID = unsent.answer.optionID
        note = unsent.answer.note ?? ""
    }

    func answer(for open: OpenCard) -> AnswerSubmission? {
        Self.answer(for: open, optionID: chosenOptionID, note: note)
    }

    /// The answer to send for a card with what was entered, if it can be decided as it is.
    static func answer(for open: OpenCard, optionID: String?, note: String) -> AnswerSubmission? {
        guard let version = open.answerableVersion else { return nil }
        return AnswerSubmission(questionID: open.questionID, version: version, card: open.card, optionID: optionID, note: note)
    }

    /// Sends the answer and opens the next question waiting (spec 7.2).
    func decide(_ open: OpenCard) async {
        guard let answer = answer(for: open), await submit(answer) else { return }
        selection = toYou.first?.id
        entered[answer.questionID] = nil
    }

    /// Sends an answer without touching the main window's selection, as the popover does. Returns
    /// false when the question is already being sent.
    @discardableResult
    func submit(_ answer: AnswerSubmission) async -> Bool {
        guard !account.sending.contains(answer.questionID) else { return false }
        unsent = nil
        let sending = account.send(answer)
        await showStored()
        Task { await self.report(sending, for: answer) }
        return true
    }

    private func report(_ sending: Task<Decision, Error>, for answer: AnswerSubmission) async {
        do {
            _ = try await sending.value
        } catch QuestionsService.Failure.refused(let refusal) {
            unsent = UnsentAnswer(answer: answer, message: refusal.message, canDecideAgain: refusal == .changed)
        } catch QuestionsService.Failure.gone {
            unsent = UnsentAnswer(answer: answer, message: Self.gone, canDecideAgain: false)
        } catch where KomadoSession.requiresSignIn(error) {
            await account.signedOut()
        } catch {
            unsent = UnsentAnswer(
                answer: answer,
                message: String(localized: "Your answer could not be sent. Check the connection and decide again."),
                canDecideAgain: true
            )
        }
    }

    private var questions: QuestionsService { QuestionsService(client: account.session.client) }

    func history(of question: Question) async -> [QuestionHistory.Entry] {
        do {
            return QuestionHistory.entries(of: try await questions.detail(question.id))
        } catch where KomadoSession.requiresSignIn(error) {
            await account.signedOut()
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
            await account.signedOut()
            throw error
        }
        try? await account.sync?.syncNow()
    }

    /// A question the user asked to see from elsewhere, such as a notification; the menu bar opens
    /// the inbox window for it.
    private(set) var revealRequest = 0

    func reveal(_ questionID: String, in section: Inbox.Section) {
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
    var canDecide: Bool { openCard.flatMap(answer(for:)) != nil }
    /// Only an open question still waiting for this user can be put on hold for a clarification (spec 4).
    var canAskForClarification: Bool { openCard?.answerableVersion != nil && openCard?.state?.known == .open }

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
    var needSupplementCount: Int { fromYou.count { $0.state.known == .clarifying } }

    /// The option whose sample is in the preview, if any.
    var previewingOptionID: String? {
        if case .sample(let optionID) = preview { return optionID }
        return nil
    }

    /// The open question, while it waits for this user, to copy for their own Claude session.
    var copyableQuestion: Question? {
        guard let open = openCard, open.answerableVersion != nil else { return nil }
        return open.question
    }

    /// Puts the question on the clipboard for the user's own Claude session (spec 7.2, D-117).
    func copyForClaude(_ question: Question) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(InboxReport.forClaude(question), forType: .string)
    }

    /// The decision bar's button: the option and kind being decided.
    func decideLabel(for open: OpenCard) -> String {
        AnswerSubmission.buttonLabel(card: open.card, optionID: chosenOptionID)
    }

    func selectNext() { moveSelection(by: 1) }
    func selectPrevious() { moveSelection(by: -1) }

    private func moveSelection(by step: Int) {
        let ids: [String] =
            switch section {
            case .toYou: shownToYou.map(\.id)
            case .fromYou: shownFromYou.map(\.id)
            case .decisions: shownDecisions.map(\.id)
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
            await account.signedOut()
            return nil
        } catch {
            return String(localized: "It could not be sent. Try again.")
        }
    }
}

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
    }

    /// The answer just made, which can be undone until it is sent.
    struct Submitted {
        let draft: AnswerDraft
        let label: String
    }

    /// An option's HTML sample opened with "Try it out".
    struct Sample: Identifiable {
        let questionID: String
        let option: Components.Schemas.QuestionOption
        var id: String { "\(questionID)/\(option.id)" }
    }

    private let account: AccountModel
    var section: Inbox.Section = .toYou
    /// Changing the selection drops what belonged to the previous card.
    var selection: String? {
        didSet {
            guard selection != oldValue else { return }
            chosenOptionID = nil
            sample = nil
            note = ""
        }
    }
    /// The option chosen on the open card, which the decision bar sends.
    var chosenOptionID: String?
    var sample: Sample?
    var note = ""
    /// Answers still in their undo window, newest last; each leaves when its window ends.
    private(set) var undoable: [Submitted] = []
    /// Shown when an answer could not be saved on this Mac.
    private(set) var saveWarning: String?
    var submitted: Submitted? { undoable.last }
    var decisionSearch = ""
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
    var lastSyncedAt: Date? { account.lastSyncedAt }
    var isAway: Bool { account.me?.away ?? false }
    var assets: AssetLoader { account.assets }
    var htmlNetwork: HTMLNetwork { account.htmlNetwork }

    /// Decisions found on the server for the current search, beyond what this Mac has synced.
    private(set) var foundOnServer: [Decision] = []

    var decisions: [Decision] {
        Inbox.merged(Inbox.search(allDecisions, matching: decisionSearch), foundOnServer)
    }

    /// Looks the search up on the server too, so decisions older than the synced history are found.
    func searchServer() async {
        let text = decisionSearch.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else {
            foundOnServer = []
            return
        }
        // Typing goes on while this waits; only the last search's answer is kept.
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled, let found = try? await questions.searchDecisions(text) else { return }
        foundOnServer = found
        for decision in found { decisionsByID[decision.id] = decision }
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
                state: question.state
            )
        }
        if let decision = decisionsByID[selection] {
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
            return
        }
        let questions = await account.store.questions()
        toYou = Inbox.toYou(questions, me: me)
        fromYou = Inbox.fromYou(questions, me: me)
        // A question can be in both lists when its asker and recipient are the same user.
        questionsByID = Dictionary((toYou + fromYou).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        allDecisions = Inbox.decisions(await account.store.decisions())
        decisionsByID = Dictionary(allDecisions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        incomingRequests = await account.store.connections().count { $0.state == .incoming }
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
        return AnswerDraft(questionID: open.questionID, version: version, card: open.card, optionID: chosenOptionID, note: note)
    }

    /// Queues the answer behind the undo window and opens the next question waiting (spec 7.2).
    func decide(_ open: OpenCard) async {
        guard let draft = draft(for: open), let answers = account.answers else { return }
        account.refusedAnswer = nil
        let saved = await answers.submit(draft)
        saveWarning = saved ? nil : String(localized: "This answer could not be saved on this Mac. Keep komado open until it is sent.")
        let label = AnswerDraft.buttonLabel(card: open.card, optionID: draft.optionID)
        undoable.removeAll { $0.draft.questionID == draft.questionID }
        undoable.append(Submitted(draft: draft, label: label))
        let pending = await answers.pendingIDs
        selection = toYou.first { !pending.contains($0.id) }?.id
        await account.updateUnansweredCount()
        Task {
            try? await Task.sleep(for: AnswerQueue.undoWindow)
            undoable.removeAll { $0.draft == draft }
        }
    }

    /// Takes the answer back and reopens its question with what was entered.
    func undo() async {
        guard let submitted else { return }
        undoable.removeLast()
        // Too late when sending has already begun; the bar just goes away.
        guard await account.answers?.undo(submitted.draft.questionID) == true else { return }
        await account.updateUnansweredCount()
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

    /// The clarification requests and supplements on a question, as synced.
    func replies(for questionID: String) async -> [Components.Schemas.Reply] {
        await account.store.replies(for: questionID)
    }

    /// Sends a clarification request (as the recipient) or a supplement (as the asker); nil when it
    /// went through, otherwise why not.
    func reply(to questionID: String, body: String) async -> String? {
        guard let question = questionsByID[questionID] else { return String(localized: "This question is no longer there.") }
        do {
            _ = try await questions.reply(to: question, body: body)
            account.syncSoon()
            return nil
        } catch QuestionsService.Failure.refused(let refusal) {
            return refusal.message
        } catch QuestionsService.Failure.gone {
            return String(localized: "This question is no longer there.")
        } catch where KomadoSession.requiresSignIn(error) {
            await account.sessionExpired()
            return nil
        } catch {
            return String(localized: "It could not be sent. Try again.")
        }
    }

    /// Connections a received question can be forwarded to: connected, and not its asker (spec 6.3).
    func forwardTargets(for questionID: String) async -> [Components.Schemas.UserSummary] {
        let asker = questionsByID[questionID]?.asker.userId
        return await account.store.connections()
            .filter { $0.state == .connected && $0.user.userId != asker }
            .map(\.user)
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    /// Forwards the question; nil when it went through, otherwise why not.
    func forward(_ questionID: String, to handle: String) async -> String? {
        guard let question = questionsByID[questionID] else { return String(localized: "This question is no longer there.") }
        do {
            try await questions.forward(question, to: handle)
            selection = nil
            account.syncSoon()
            return nil
        } catch QuestionsService.Failure.refused(let refusal) {
            return refusal.message
        } catch QuestionsService.Failure.cannotForward {
            return String(localized: "This person cannot take the question.")
        } catch QuestionsService.Failure.gone {
            return String(localized: "This question is no longer there.")
        } catch where KomadoSession.requiresSignIn(error) {
            await account.sessionExpired()
            return nil
        } catch {
            return String(localized: "It could not be sent. Try again.")
        }
    }

    /// Connections a question of the user's can be resent to: connected, other than its recipient.
    func resendTargets(for question: Question) async -> [Components.Schemas.UserSummary] {
        await account.store.connections()
            .filter { $0.state == .connected && $0.user.userId != question.recipient?.userId }
            .map(\.user)
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    /// Sends the question again to someone else (D-078); nil when it went through.
    func resend(_ question: Question, to handle: String) async -> String? {
        do {
            if QuestionHistory.canCancel(question) {
                try await questions.cancel(question)
            }
            let decision = await account.store.decision(for: question.id)
            let sent = try await questions.ask(Resend.card(from: question, decision: decision, to: handle))
            await account.store.remember(sent)
            account.syncSoon()
            section = .fromYou
            selection = sent.id
            return nil
        } catch QuestionsService.Failure.refused(let refusal) {
            return refusal.cancelMessage
        } catch QuestionsService.Failure.cannotForward {
            return String(localized: "This person cannot take the question.")
        } catch where KomadoSession.requiresSignIn(error) {
            await account.sessionExpired()
            return nil
        } catch {
            return String(localized: "It could not be sent. Try again.")
        }
    }
}

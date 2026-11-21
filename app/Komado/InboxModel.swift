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
        }
    }
    /// The option chosen on the open card, which the decision bar sends.
    var chosenOptionID: String?
    var sample: Sample?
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

    var decisions: [Decision] { Inbox.search(allDecisions, matching: decisionSearch) }

    var openCard: OpenCard? {
        guard let selection else { return nil }
        if let question = questionsByID[selection] {
            return OpenCard(questionID: question.id, card: question.card, decidedOptionID: nil)
        }
        if let decision = decisionsByID[selection] {
            return OpenCard(questionID: decision.questionId, card: decision.card, decidedOptionID: decision.optionId)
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
}

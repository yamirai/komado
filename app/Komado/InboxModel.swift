// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore

/// The inbox window's lists, reread from the store after each sync round (spec 7.2).
@MainActor
@Observable
final class InboxModel {
    private let account: AccountModel
    var section: Inbox.Section = .toYou
    var selection: String? {
        didSet { if selection != oldValue { chosenOptionID = nil } }
    }
    /// The option chosen on the open card, which the decision bar sends.
    var chosenOptionID: String?
    /// The option whose HTML sample is open with "Try it out".
    var tryingOption: Components.Schemas.QuestionOption?
    var decisionSearch = ""
    private(set) var toYou: [Question] = []
    private(set) var fromYou: [Question] = []
    private(set) var allDecisions: [Decision] = []
    private(set) var incomingRequests = 0

    init(account: AccountModel) {
        self.account = account
    }

    var syncRevision: Int { account.syncRevision }
    var lastSyncedAt: Date? { account.lastSyncedAt }
    var isAway: Bool { account.me?.away ?? false }
    var assets: AssetLoader { account.assets }
    var htmlNetwork: HTMLNetwork { account.htmlNetwork }

    var decisions: [Decision] { Inbox.decisions(allDecisions, matching: decisionSearch) }

    func showStored() async {
        guard let me = account.me?.userId else {
            // Signed out: nothing from the previous sign-in stays on screen.
            (toYou, fromYou, allDecisions, incomingRequests, selection) = ([], [], [], 0, nil)
            return
        }
        let questions = await account.store.questions()
        toYou = Inbox.toYou(questions, me: me)
        fromYou = Inbox.fromYou(questions, me: me)
        allDecisions = await account.store.decisions()
        incomingRequests = await account.store.connections().count { $0.state == .incoming }
    }

    var selectedQuestion: Question? {
        (toYou + fromYou).first { $0.id == selection }
    }

    var selectedDecision: Decision? {
        allDecisions.first { $0.id == selection }
    }
}

extension Components.Schemas.QuestionOption: @retroactive Identifiable {}

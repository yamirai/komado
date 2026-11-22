// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore

/// What komado-mcp and komado-hook can ask the app (D-071). Each tool adds its method here.
@MainActor
struct BridgeMethods {
    let account: AccountModel

    func handle(_ request: BridgeRequest) async -> BridgeResponse {
        IntegrationSignals.recordCall(method: request.method, at: Date())
        do {
            return BridgeResponse(id: request.id, result: try await result(for: request))
        } catch let error as BridgeError {
            return BridgeResponse(id: request.id, error: error)
        } catch QuestionsService.Failure.gone {
            return BridgeResponse(id: request.id, error: Self.notYours)
        } catch let error as QuestionSender.Failure {
            return BridgeResponse(id: request.id, error: BridgeError(code: "refused", message: error.message))
        } catch where KomadoSession.requiresSignIn(error) {
            await account.sessionExpired()
            return BridgeResponse(id: request.id, error: Self.signInFirst)
        } catch {
            return BridgeResponse(id: request.id, error: BridgeError(code: "failed", message: "The komado server could not be reached. Try again later."))
        }
    }

    static let signInFirst = BridgeError(code: "signed_out", message: "Sign in to the komado app first.")

    private func result(for request: BridgeRequest) async throws -> JSONValue {
        switch request.method {
        case "ask":
            guard account.me?.handle != nil else { throw Self.signInFirst }
            guard var card = request.params?["card"]?.objectValue, let directory = request.params?["directory"]?.stringValue,
                directory.hasPrefix("/")
            else { throw BridgeError.invalidParams }
            let recipient = try await recipient(for: card, directory: directory)
            card["to"] = .string(recipient.handle)
            let question = try await QuestionSender(client: account.session.client).send(
                card: .object(card),
                sessionID: request.params?["sessionId"]?.stringValue,
                directory: URL(fileURLWithPath: directory, isDirectory: true)
            )
            // Kept at once, so "From you" and an immediate komado_status show it before the next sync.
            await account.store.remember(question)
            account.syncSoon()
            var result: [String: JSONValue] = ["questionId": .string(question.id)]
            if recipient.away { result["note"] = .string("\(recipient.handle) is away and may answer later.") }
            return .object(result)
        case "status":
            return .string(try await status(request.params))
        case "cancel":
            return .string(try await cancel(request.params))
        case "inbox":
            return .string(try await inbox(request.params))
        case "search":
            return .string(try await search(request.params))
        case "reply":
            return .string(try await reply(request.params))
        case "answer":
            return .string(try await answer(request.params))
        case "undelivered":
            return try await undelivered(request.params)
        case "delivered":
            guard let params = request.params,
                let handOff = try? JSONDecoder().decode(HandOff.self, from: JSONEncoder().encode(params))
            else { throw BridgeError.invalidParams }
            await account.deliveries?.confirm(handOff)
            account.syncSoon()
            return .null
        default:
            throw BridgeError.unknownMethod
        }
    }

    /// The user's own questions: one by ID, or this session's most recent (spec 8.1 komado_status).
    private func status(_ params: JSONValue?) async throws -> String {
        guard let me = account.me?.userId else { throw Self.signInFirst }
        let questions = QuestionsService(client: account.session.client)
        if let id = params?["questionId"]?.stringValue {
            let detail = try await questions.detail(id)
            guard detail.question.asker.userId == me else { throw Self.notYours }
            return StatusReport.render(detail.question, decision: detail.decision, replies: detail.replies)
        }
        let own = StatusReport.ownQuestions(await account.store.questions(), me: me, session: params?["sessionId"]?.stringValue)
        guard !own.isEmpty else { return "No questions have been sent from this session." }
        var reports: [String] = []
        for question in own {
            var (current, decision, replies) = (question, await account.store.decision(for: question.id), [Components.Schemas.Reply]())
            // The local store keeps no reply text, so a question with a clarification request is read in full.
            var unreadable = ""
            if question.state == .clarifying {
                if let detail = try? await questions.detail(question.id) {
                    (current, decision, replies) = (detail.question, detail.decision, detail.replies)
                } else {
                    unreadable = "\n(The clarification request could not be read now; ask for this question by its ID.)"
                }
            }
            reports.append(StatusReport.render(current, decision: decision, replies: replies) + unreadable)
        }
        return reports.joined(separator: "\n\n")
    }
    static let notYours = BridgeError(code: "not_found", message: "No question of yours has this ID.")

    /// What the hooks hand to the asking session: its answers and clarification requests not yet
    /// handed over, each recorded as handed off as it is taken (spec 8.4).
    private func undelivered(_ params: JSONValue?) async throws -> JSONValue {
        guard let session = params?["sessionId"]?.stringValue else { throw BridgeError.invalidParams }
        guard let me = account.me?.userId, let deliveries = account.deliveries else { return try Self.json(HandOff()) }
        let own = StatusReport.ownQuestions(await account.store.questions(), me: me, session: session, limit: nil)
        let store = account.store
        return try Self.json(await deliveries.take(from: own) { await store.decision(for: $0) })
    }

    static func json(_ value: some Encodable) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))
    }

    /// Questions waiting for the user, or one in full (spec 8.1 komado_inbox). Each call is a sign
    /// that the side window is alive (spec 8.5).
    private func inbox(_ params: JSONValue?) async throws -> String {
        guard let me = account.me?.userId else { throw Self.signInFirst }
        SideWindowWatch.recordInboxCall(from: params?["directory"]?.stringValue, home: KomadoHome(), at: Date())
        let waiting = Inbox.toYou(await account.store.questions(), me: me)
        guard let id = params?["questionId"]?.stringValue else { return InboxReport.list(waiting) }
        guard let question = waiting.first(where: { $0.id == id }) else {
            throw BridgeError(code: "not_found", message: "No question waiting for you has this ID.")
        }
        return InboxReport.detail(question)
    }

    /// The recipient the card names, checked against the user's connections; a card naming nobody
    /// or someone else is refused with suggestions (spec 8.2).
    private func recipient(for card: [String: JSONValue], directory: String) async throws -> Components.Schemas.UserSummary {
        guard let me = account.me?.userId else { throw Self.signInFirst }
        if let to = card["to"], to.stringValue == nil { throw BridgeError.invalidParams }
        var check = await checkRecipient(card, me: me, directory: directory)
        if case .unknown = check {
            // A connection made a moment ago may not be synced yet.
            try? await account.sync?.syncNow()
            check = await checkRecipient(card, me: me, directory: directory)
        }
        guard case .send(let person) = check else {
            throw BridgeError(code: "recipient_needed", message: RecipientCheck.explanation(check) ?? "")
        }
        return person
    }

    private func checkRecipient(_ card: [String: JSONValue], me: String, directory: String) async -> RecipientCheck.Outcome {
        let (people, suggestions) = await suggestions(me: me, directory: directory, threadID: card["thread"]?["id"]?.stringValue, topic: nil)
        return RecipientCheck.resolve(card["to"]?.stringValue, connections: people, suggestions: suggestions)
    }

    /// The user's connected people and who among them to ask first (spec 8.2).
    private func suggestions(
        me: String,
        directory: String?,
        threadID: String?,
        topic: String?
    ) async -> (people: [Components.Schemas.UserSummary], ranked: [Components.Schemas.UserSummary]) {
        let people = Inbox.connectedPeople(await account.store.connections(), excluding: [me])
        let ranked = RecipientSuggestions.rank(
            threadID: threadID,
            topic: topic,
            audience: directory.map { ProjectAudience.load(from: URL(fileURLWithPath: $0, isDirectory: true)) } ?? [:],
            sent: await account.store.questions().filter { $0.asker.userId == me },
            favorites: Favorites(server: account.serverURL, userID: me).userIDs,
            connections: people,
            now: Date()
        )
        return (people, ranked)
    }

    /// Past decisions and recipient suggestions for Claude (spec 8.1 komado_search, 8.2). The
    /// suggestions are local, so they come back even when the server cannot be searched.
    private func search(_ params: JSONValue?) async throws -> String {
        guard let me = account.me?.userId else { throw Self.signInFirst }
        let text = params?["query"]?.stringValue ?? ""
        var decisions: [Decision]? = []
        if !text.isEmpty {
            decisions = try? await QuestionsService(client: account.session.client).searchDecisions(text, limit: 10)
        }
        let (_, ranked) = await suggestions(
            me: me,
            directory: params?["directory"]?.stringValue,
            threadID: params?["threadId"]?.stringValue,
            topic: params?["topic"]?.stringValue
        )
        return SearchReport.render(decisions: decisions, suggestions: Array(ranked.prefix(5)))
    }

    /// An answer the user told Claude to send (spec 8.6): it waits out the undo window like one
    /// decided in the app, and the notification can take it back.
    private func answer(_ params: JSONValue?) async throws -> String {
        guard let me = account.me?.userId, let answers = account.answers, let drafts = account.claudeDrafts else {
            throw Self.signInFirst
        }
        guard let id = params?["questionId"]?.stringValue else { throw BridgeError.invalidParams }
        // Anything but a plain true or false is refused, so a draft is never sent by mistake.
        if let flag = params?["draft"], flag.boolValue == nil { throw BridgeError.invalidParams }
        let asDraft = params?["draft"]?.boolValue == true
        guard let question = Inbox.toYou(await account.store.questions(), me: me).first(where: { $0.id == id }),
            !(await answers.pendingIDs.contains(id))
        else {
            throw BridgeError(code: "not_waiting", message: "\(id) is not waiting for the user's decision.")
        }
        guard let draft = AnswerDraft(
            questionID: id,
            version: Int(question.version),
            card: question.card,
            optionID: params?["optionId"]?.stringValue,
            note: params?["note"]?.stringValue ?? "",
            via: asDraft ? .claudeDraft : .claudeSession
        ) else {
            throw BridgeError(
                code: "invalid_answer",
                message: "Give an optionId from the card for a choice, or a note for an open question."
            )
        }
        let label = AnswerDraft.buttonLabel(card: question.card, optionID: draft.optionID)
        if asDraft {
            do { try drafts.save(draft) } catch { throw BridgeError(code: "not_saved", message: "The draft could not be saved.") }
            account.draftsChanged += 1
            return "Saved \"\(label)\" on \(id) as a draft. The user confirms, changes or discards it in the komado app."
        }
        let saved = await answers.submit(draft)
        // The answer replaces any draft for the question.
        if drafts.draft(for: id) != nil {
            try? drafts.remove(id)
            account.draftsChanged += 1
        }
        account.notifyClaudeAnswer(question, label)
        account.holdForUndo(draft, label: label)
        await account.updateUnansweredCount()
        let seconds = AnswerQueue.undoWindow.components.seconds
        return "Sending \"\(label)\" on \(id) in \(seconds) seconds. The user can undo it from the notification or the komado inbox."
            + (saved ? "" : " It could not be saved on this Mac, so it is lost if komado quits before then.")
    }

    /// A clarification request on a question waiting for the user, or a supplement on one of the
    /// user's own (spec 8.1 komado_reply); the server tells which from who sends it.
    private func reply(_ params: JSONValue?) async throws -> String {
        guard account.me != nil else { throw Self.signInFirst }
        guard let id = params?["questionId"]?.stringValue, let body = params?["body"]?.stringValue,
            !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw BridgeError.invalidParams }
        let questions = QuestionsService(client: account.session.client)
        let question = try await questions.detail(id).question
        do {
            let sent = try await questions.reply(to: question, body: body)
            account.syncSoon()
            return sent.kind == .clarification
                ? "Asked \(ServerText.handle(question.asker.handle)) for clarification on \(ServerText.id(id))."
                : "Added a supplement to \(id); it is waiting for an answer again."
        } catch QuestionsService.Failure.refused(let refusal) {
            throw BridgeError(code: "refused", message: refusal.message)
        }
    }

    /// Cancels one of the user's own questions at its current version (spec 8.1 komado_cancel).
    private func cancel(_ params: JSONValue?) async throws -> String {
        guard let me = account.me?.userId else { throw Self.signInFirst }
        guard let id = params?["questionId"]?.stringValue else { throw BridgeError.invalidParams }
        let questions = QuestionsService(client: account.session.client)
        let question = try await questions.detail(id).question
        guard question.asker.userId == me else { throw Self.notYours }
        do {
            try await questions.cancel(question)
        } catch QuestionsService.Failure.refused(let refusal) {
            throw BridgeError(code: "refused", message: refusal.cancelMessage)
        }
        account.syncSoon()
        return "Cancelled \(id). Its recipient no longer sees it."
    }
}

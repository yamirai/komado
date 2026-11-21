// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore

/// What komado-mcp and komado-hook can ask the app (D-071). Each tool adds its method here.
@MainActor
struct BridgeMethods {
    let account: AccountModel

    func handle(_ request: BridgeRequest) async -> BridgeResponse {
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
            card["to"] = .string(recipient.person.handle)
            let question = try await QuestionSender(client: account.session.client).send(
                card: .object(card),
                sessionID: request.params?["sessionId"]?.stringValue,
                directory: URL(fileURLWithPath: directory, isDirectory: true)
            )
            // Kept at once, so "From you" and an immediate komado_status show it before the next sync.
            await account.store.remember(question)
            account.syncSoon()
            var notes: [String] = []
            if recipient.chosen { notes.append("Asking \(recipient.person.handle), the first suggestion.") }
            if recipient.person.away { notes.append("\(recipient.person.handle) is away and may answer later.") }
            return .object(["questionId": .string(question.id), "note": .string(notes.joined(separator: " "))])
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
        account.recordInboxCall()
        let waiting = Inbox.toYou(await account.store.questions(), me: me)
        guard let id = params?["questionId"]?.stringValue else { return InboxReport.list(waiting) }
        guard let question = waiting.first(where: { $0.id == id }) else {
            throw BridgeError(code: "not_found", message: "No question waiting for you has this ID.")
        }
        return InboxReport.detail(question)
    }

    /// The card's recipient checked against the user's connections, or the first suggestion when the
    /// card names nobody (spec 8.2).
    private func recipient(
        for card: [String: JSONValue],
        directory: String
    ) async throws -> (person: Components.Schemas.UserSummary, chosen: Bool) {
        guard let me = account.me?.userId else { throw Self.signInFirst }
        let people = Inbox.connectedPeople(await account.store.connections(), excluding: [me])
        let suggestions = RecipientSuggestions.rank(
            threadID: card["thread"]?["id"]?.stringValue,
            topic: nil,
            audience: ProjectAudience.load(from: URL(fileURLWithPath: directory, isDirectory: true)),
            sent: await account.store.questions().filter { $0.asker.userId == me },
            favorites: Favorites().userIDs,
            connections: people,
            now: Date()
        )
        switch RecipientCheck.resolve(card["to"]?.stringValue, connections: people, suggestions: suggestions) {
        case .send(let person, let chosen):
            return (person, chosen)
        case .nobody:
            throw BridgeError(code: "no_recipient", message: "Name a recipient: you have no connections in komado yet.")
        case .unknown(let named, let close):
            let hint = close.isEmpty
                ? (suggestions.first.map { " Suggested: \($0.handle)." } ?? "")
                : " Close matches: \(close.map(\.handle).joined(separator: ", "))."
            throw BridgeError(code: "recipient_not_connected", message: "\(named) is not one of your connections.\(hint)")
        }
    }

    /// Past decisions and recipient suggestions for Claude (spec 8.1 komado_search, 8.2).
    private func search(_ params: JSONValue?) async throws -> String {
        guard let me = account.me?.userId else { throw Self.signInFirst }
        let text = params?["query"]?.stringValue ?? ""
        let decisions = text.isEmpty ? [] : try await QuestionsService(client: account.session.client).searchDecisions(text, limit: 10)
        let audience = params?["directory"]?.stringValue.map { ProjectAudience.load(from: URL(fileURLWithPath: $0, isDirectory: true)) } ?? [:]
        let questions = await account.store.questions()
        let suggestions = RecipientSuggestions.rank(
            threadID: params?["threadId"]?.stringValue,
            topic: params?["topic"]?.stringValue,
            audience: audience,
            sent: questions.filter { $0.asker.userId == me },
            favorites: Favorites().userIDs,
            connections: Inbox.connectedPeople(await account.store.connections(), excluding: [me]),
            now: Date()
        )
        return SearchReport.render(decisions: decisions, suggestions: Array(suggestions.prefix(5)))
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
                ? "Asked \(question.asker.handle) for clarification on \(id)."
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

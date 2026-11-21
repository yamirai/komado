// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore

/// What komado-mcp and komado-hook can ask the app (D-071). Each tool adds its method here.
@MainActor
struct BridgeMethods {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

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
        case "ping":
            // Lets komado-mcp check that the app is running and which version it talks to.
            return .object(["version": .string(Self.version)])
        case "ask":
            guard account.me?.handle != nil else { throw Self.signInFirst }
            guard case .object(let params)? = request.params, let card = params["card"] else { throw BridgeError.badRequest }
            guard case .string(let directory)? = params["directory"], directory.hasPrefix("/") else { throw BridgeError.badRequest }
            var sessionID: String?
            if case .string(let id)? = params["sessionId"] { sessionID = id }
            let id = try await QuestionSender(client: account.session.client).send(
                card: card,
                sessionID: sessionID,
                directory: URL(fileURLWithPath: directory, isDirectory: true)
            )
            // The new question shows under "From you" after the next sync.
            Task { try? await account.sync?.syncNow() }
            return .object(["questionId": .string(id)])
        case "status":
            return .string(try await status(request.params))
        default:
            throw BridgeError.unknownMethod
        }
    }

    /// The user's own questions: one by ID, or this session's most recent (spec 8.1 komado_status).
    private func status(_ params: JSONValue?) async throws -> String {
        guard let me = account.me?.userId else { throw Self.signInFirst }
        var fields: [String: JSONValue] = [:]
        if case .object(let object)? = params { fields = object }
        let questions = QuestionsService(client: account.session.client)
        if case .string(let id)? = fields["questionId"] {
            let detail = try await questions.detail(id)
            guard detail.question.asker.userId == me else { throw Self.notYours }
            return StatusReport.render(detail.question, decision: detail.decision, replies: detail.replies)
        }
        var session: String?
        if case .string(let id)? = fields["sessionId"] { session = id }
        let own = await account.store.questions()
            .filter { $0.asker.userId == me && (session == nil || $0.sessionId == session) }
            .sorted { $0.createdAt > $1.createdAt }
            .prefix(Self.statusLimit)
        guard !own.isEmpty else { return "No questions have been sent from this session." }
        var reports: [String] = []
        for question in own {
            // The local store keeps no reply text, so a question with a clarification request is read in full.
            if question.state == .clarifying, let detail = try? await questions.detail(question.id) {
                reports.append(StatusReport.render(detail.question, decision: detail.decision, replies: detail.replies))
            } else {
                reports.append(StatusReport.render(question, decision: await account.store.decision(for: question.id), replies: []))
            }
        }
        return reports.joined(separator: "\n\n")
    }

    static let statusLimit = 20
    static let notYours = BridgeError(code: "not_found", message: "No question of yours has this ID.")
}

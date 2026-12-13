// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// What happened to one of the user's own questions, in order: sent → clarification → decided →
/// delivered (spec 7.2).
public enum QuestionHistory {
    public enum Step: Equatable, Sendable {
        case sent
        case clarification(String)
        case supplement(String)
        case decided
        case delivered
        case cancelled
    }

    public struct Entry: Equatable, Sendable {
        public let step: Step
        public let at: Date
        public let by: String?
    }

    public static func entries(of detail: Components.Schemas.QuestionDetail) -> [Entry] {
        let question = detail.question
        var entries = [Entry(step: .sent, at: question.createdAt, by: question.asker.displayName)]
        for reply in detail.replies {
            let step: Step = reply.kind.known == .clarification ? .clarification(reply.body) : .supplement(reply.body)
            entries.append(Entry(step: step, at: reply.createdAt, by: reply.author.displayName))
        }
        if let decision = detail.decision {
            entries.append(Entry(step: .decided, at: decision.decidedAt, by: decision.decidedBy?.displayName))
        }
        // The question's last change is when it reached the session or was cancelled.
        switch question.state.known {
        case .delivered: entries.append(Entry(step: .delivered, at: question.updatedAt, by: nil))
        case .cancelled: entries.append(Entry(step: .cancelled, at: question.updatedAt, by: question.asker.displayName))
        default: break
        }
        // Entries at the same time keep the order above: sent, replies, decided, then the end.
        return entries.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map(\.element)
    }

    /// Not yet decided or cancelled: waiting for an answer or for a supplement (spec 4).
    public static func isWaiting(_ question: Question) -> Bool {
        question.state.known == .open || question.state.known == .clarifying
    }

    /// A question still waiting whose recipient's account is gone (spec 4, 6.3): nobody can answer
    /// it until it is resent.
    public static func hasInvalidRecipient(_ question: Question) -> Bool {
        question.recipient == nil && isWaiting(question)
    }

    /// Only a question nobody has decided yet can be cancelled.
    public static func canCancel(_ question: Question) -> Bool {
        isWaiting(question)
    }
}

/// Reading one question in full and cancelling the user's own question.
public struct QuestionsService: Sendable {
    public enum Failure: Error, Equatable {
        /// Already decided, cancelled or changed; the refusal says which.
        case refused(AnswerRefusal)
        /// The question is no longer there for this user.
        case gone
        /// The person chosen cannot be asked: not a connection, or the asker.
        case recipientRefused
        /// The card was not accepted; the server's reason.
        case invalidCard(String)
        /// A resend cancelled the original but could not send the new question.
        case cancelledNotResent
        /// The server's send-rate limit was reached (429 `rate_limited`), such as searches per hour.
        case rateLimited
        case failed
    }

    let client: Client

    public init(client: Client) {
        self.client = client
    }

    public func detail(_ questionID: String) async throws -> Components.Schemas.QuestionDetail {
        switch try await client.questionsGet(path: .init(id: questionID)) {
        case .ok(let ok): return try ok.body.json
        case .notFound, .forbidden: throw Failure.gone
        case .unauthorized: throw KomadoSession.Failure.signedOut
        default: throw Failure.failed
        }
    }

    /// A clarification request from the recipient or a supplement from the asker (spec 4); the
    /// server tells which from who sends it.
    public func reply(to question: Question, body: String) async throws -> Components.Schemas.Reply {
        let body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        switch try await client.questionsReply(path: .init(id: question.id), body: .json(.init(version: question.version, body: body))) {
        case .created(let created): return try created.body.json
        case .conflict(let conflict): throw Failure.refused(AnswerRefusal(try? conflict.body.applicationProblemJson))
        case .unprocessableContent(let invalid): throw Failure.refused(AnswerRefusal(try? invalid.body.applicationProblemJson))
        case .notFound, .forbidden: throw Failure.gone
        case .unauthorized: throw KomadoSession.Failure.signedOut
        default: throw Failure.failed
        }
    }

    /// Sends an answer at once, from the app or from Claude (spec 7.2, 8.6, D-116).
    public func answer(_ answer: AnswerSubmission) async throws -> Decision {
        switch try await client.questionsAnswer(path: .init(id: answer.questionID), body: .json(answer.request)) {
        case .ok(let ok): return try ok.body.json
        case .conflict(let conflict): throw Failure.refused(AnswerRefusal(try? conflict.body.applicationProblemJson))
        case .unprocessableContent(let invalid): throw Failure.refused(AnswerRefusal(try? invalid.body.applicationProblemJson))
        case .badRequest(let invalid): throw Failure.refused(AnswerRefusal(try? invalid.body.applicationProblemJson))
        case .contentTooLarge(let large): throw Failure.refused(AnswerRefusal(try? large.body.applicationProblemJson))
        case .notFound, .forbidden: throw Failure.gone
        case .unauthorized: throw KomadoSession.Failure.signedOut
        default: throw Failure.failed
        }
    }

    /// Past decisions on the server matching the text in title or thread name, newest first (spec 6.4).
    public func searchDecisions(_ text: String, limit: Int = 50) async throws -> [Decision] {
        switch try await client.v1SearchDecisions(query: .init(q: text, limit: Int32(limit))) {
        case .ok(let ok): return try ok.body.json.decisions
        case .unauthorized: throw KomadoSession.Failure.signedOut
        case .tooManyRequests: throw Failure.rateLimited
        default: throw Failure.failed
        }
    }

    /// Sends a card the user wrote in the app; refusals such as an unconnected recipient say why.
    public func ask(_ card: Components.Schemas.QuestionCard) async throws -> Question {
        switch try await client.questionsCreate(body: .json(.init(card: card))) {
        case .created(let created): return try created.body.json
        case .forbidden: throw Failure.recipientRefused
        case .unprocessableContent(let invalid):
            let problem = try? invalid.body.applicationProblemJson
            if problem?.code.known == .recipientNotConnected { throw Failure.recipientRefused }
            throw Failure.invalidCard(problem?.detail ?? problem?.title ?? "")
        case .unauthorized: throw KomadoSession.Failure.signedOut
        default: throw Failure.failed
        }
    }

    /// Sends a question again to someone else (D-078): an original still waiting is cancelled
    /// first, so only one person is asked at a time.
    public func resend(_ question: Question, decision: Decision?, to handle: String) async throws -> Question {
        let cancelled = QuestionHistory.canCancel(question)
        if cancelled {
            do {
                try await cancel(question)
            } catch Failure.refused(.cancelled) {
                // Cancelled by an earlier attempt whose send failed; this one sends it.
            }
        }
        do {
            return try await ask(Resend.card(from: question, decision: decision, to: handle))
        } catch where cancelled && !KomadoSession.requiresSignIn(error) {
            throw Failure.cancelledNotResent
        }
    }

    public func cancel(_ question: Question) async throws {
        switch try await client.questionsCancel(path: .init(id: question.id), body: .json(.init(version: question.version))) {
        case .ok: return
        case .conflict(let conflict): throw Failure.refused(AnswerRefusal(try? conflict.body.applicationProblemJson))
        case .notFound, .forbidden: throw Failure.gone
        case .unauthorized: throw KomadoSession.Failure.signedOut
        default: throw Failure.failed
        }
    }
}

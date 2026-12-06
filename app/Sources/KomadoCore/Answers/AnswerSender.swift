// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import OpenAPIRuntime

/// Sends an answer to the server at once, from the app or from Claude (spec 7.2, 8.6).
public enum AnswerSender {
    public enum Outcome: Equatable, Sendable {
        case decided(Decision)
        case refused(AnswerRefusal)
    }

    /// The server's verdict; an answer that could not reach it is refused as not sent, so the
    /// question comes back for the user to decide again.
    public static func send(_ answer: AnswerSubmission, session: KomadoSession) async -> Outcome {
        do {
            let output = try await session.client.questionsAnswer(path: .init(id: answer.questionID), body: .json(answer.request))
            switch output {
            case .ok(let ok): return .decided(try ok.body.json)
            case .conflict(let r): return .refused(AnswerRefusal(try? r.body.applicationProblemJson))
            case .forbidden(let r): return .refused(AnswerRefusal(try? r.body.applicationProblemJson))
            case .notFound(let r): return .refused(AnswerRefusal(try? r.body.applicationProblemJson))
            case .unprocessableContent(let r): return .refused(AnswerRefusal(try? r.body.applicationProblemJson))
            case .badRequest(let r): return .refused(AnswerRefusal(try? r.body.applicationProblemJson))
            case .contentTooLarge(let r): return .refused(AnswerRefusal(try? r.body.applicationProblemJson))
            default: return .refused(.notSent)
            }
        } catch {
            return .refused(.notSent)
        }
    }
}

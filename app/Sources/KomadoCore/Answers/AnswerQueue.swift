// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import OpenAPIRuntime

/// Answers wait out the undo window on the Mac before they go to the server (spec 7.1, 7.2).
public actor AnswerQueue {
    public static let undoWindow: Duration = .seconds(10)
    static let retryInterval: Duration = .seconds(30)

    public enum Outcome: Equatable, Sendable {
        case decided(Decision)
        /// The server refused the answer, with its problem code and message.
        case refused(code: String?, detail: String?)
    }

    let session: KomadoSession
    let sleep: @Sendable (Duration) async throws -> Void
    let onOutcome: @Sendable (AnswerDraft, Outcome) async -> Void
    private var waiting: [String: (draft: AnswerDraft, task: Task<Void, Never>)] = [:]

    public init(
        session: KomadoSession,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        onOutcome: @escaping @Sendable (AnswerDraft, Outcome) async -> Void
    ) {
        self.session = session
        self.sleep = sleep
        self.onOutcome = onOutcome
    }

    /// Sends the answer once the undo window has passed, unless it is undone first.
    public func submit(_ draft: AnswerDraft) {
        waiting[draft.questionID]?.task.cancel()
        let task = Task {
            do { try await sleep(Self.undoWindow) } catch { return }
            await send(draft)
        }
        waiting[draft.questionID] = (draft, task)
    }

    /// Takes the answer back if it has not been sent; true when it was still waiting.
    @discardableResult
    public func undo(_ questionID: String) -> Bool {
        guard let entry = waiting.removeValue(forKey: questionID) else { return false }
        entry.task.cancel()
        return true
    }

    public var drafts: [AnswerDraft] { waiting.values.map(\.draft) }

    /// Drops every answer still waiting, for when the user who made them is signed out.
    public func cancelAll() {
        for entry in waiting.values { entry.task.cancel() }
        waiting = [:]
    }

    private func send(_ draft: AnswerDraft) async {
        // Once sending starts the answer can no longer be undone.
        guard waiting.removeValue(forKey: draft.questionID) != nil else { return }
        while true {
            do {
                let outcome = try await deliver(draft)
                await onOutcome(draft, outcome)
                return
            } catch where KomadoSession.requiresSignIn(error) {
                return
            } catch {
                // Offline or the server is down: try again later.
                do { try await sleep(Self.retryInterval) } catch { return }
            }
        }
    }

    private func deliver(_ draft: AnswerDraft) async throws -> Outcome {
        let output = try await session.client.questionsAnswer(
            path: .init(id: draft.questionID),
            body: .json(draft.request)
        )
        switch output {
        case .ok(let ok):
            return .decided(try ok.body.json)
        case .conflict(let r):
            let problem = try? r.body.applicationProblemJson
            return .refused(code: problem?.code, detail: problem?.detail)
        case .forbidden(let r):
            let problem = try? r.body.applicationProblemJson
            return .refused(code: problem?.code, detail: problem?.detail)
        case .notFound(let r):
            let problem = try? r.body.applicationProblemJson
            return .refused(code: problem?.code, detail: problem?.detail)
        case .unprocessableContent(let r):
            let problem = try? r.body.applicationProblemJson
            return .refused(code: problem?.code, detail: problem?.detail)
        case .unauthorized:
            throw KomadoSession.Failure.signedOut
        default:
            throw Retry()
        }
    }

    struct Retry: Error {}
}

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
        case refused(AnswerRefusal)
    }

    let session: KomadoSession
    let store: any WaitingAnswerStore
    let sleep: @Sendable (Duration) async throws -> Void
    let onOutcome: @Sendable (AnswerDraft, Outcome) async -> Void
    /// Every answer the server has not taken yet, as saved in the store.
    private var unsent: [String: AnswerDraft] = [:]
    /// The undo windows still running; an answer can be undone while it has one.
    private var timers: [String: Task<Void, Never>] = [:]
    /// Answers being sent, retried until the server takes or refuses them.
    private var sends: [String: Task<Void, Never>] = [:]

    public init(
        session: KomadoSession,
        store: any WaitingAnswerStore,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        onOutcome: @escaping @Sendable (AnswerDraft, Outcome) async -> Void
    ) {
        self.session = session
        self.store = store
        self.sleep = sleep
        self.onOutcome = onOutcome
    }

    /// Takes up what an earlier run left behind with a new undo window, since the app may have
    /// quit before the user could undo it (D-108). Returns the answers, for telling the user.
    @discardableResult
    public func resume() -> [AnswerDraft] {
        var resumed: [AnswerDraft] = []
        for draft in (try? store.load()) ?? [] where unsent[draft.questionID] == nil {
            unsent[draft.questionID] = draft
            waitOutUndoWindow(draft)
            resumed.append(draft)
        }
        return resumed
    }

    /// Sends the answer once the undo window has passed, unless it is undone first. False when it
    /// could not be saved, so it would be lost if the app quit before sending.
    @discardableResult
    public func submit(_ draft: AnswerDraft) -> Bool {
        timers[draft.questionID]?.cancel()
        sends[draft.questionID]?.cancel()
        unsent[draft.questionID] = draft
        let saved = persist()
        waitOutUndoWindow(draft)
        return saved
    }

    private func waitOutUndoWindow(_ draft: AnswerDraft) {
        timers[draft.questionID] = Task {
            do { try await sleep(Self.undoWindow) } catch { return }
            // Once sending starts the answer can no longer be undone.
            guard timers.removeValue(forKey: draft.questionID) != nil else { return }
            startSending(draft)
        }
    }

    /// Takes the answer back if it has not been sent; true when it was still waiting.
    @discardableResult
    public func undo(_ questionID: String) -> Bool {
        guard let timer = timers.removeValue(forKey: questionID) else { return false }
        timer.cancel()
        unsent[questionID] = nil
        persist()
        return true
    }

    /// The questions with an answer not yet taken by the server.
    public var pendingIDs: Set<String> { Set(unsent.keys) }

    /// Stops every timer and send but keeps the saved answers, for when the session has expired:
    /// they go out once the same user signs in again.
    public func stop() {
        (Array(timers.values) + Array(sends.values)).forEach { $0.cancel() }
        timers = [:]
        sends = [:]
    }

    /// Drops every answer not yet sent, for when the account they belong to is gone.
    public func cancelAll() {
        stop()
        guard !unsent.isEmpty else { return }
        unsent = [:]
        persist()
    }

    @discardableResult
    private func persist() -> Bool {
        (try? store.save(unsent.values.sorted { $0.questionID < $1.questionID })) != nil
    }

    private func startSending(_ draft: AnswerDraft) {
        sends[draft.questionID] = Task { await send(draft) }
    }

    private func send(_ draft: AnswerDraft) async {
        while unsent[draft.questionID] == draft, !Task.isCancelled {
            do {
                let outcome = try await deliver(draft)
                guard !Task.isCancelled else { return }
                // A newer answer for the same question may have been queued meanwhile.
                if unsent[draft.questionID] == draft {
                    unsent[draft.questionID] = nil
                    persist()
                }
                await onOutcome(draft, outcome)
                return
            } catch where KomadoSession.requiresSignIn(error) {
                // Kept: it is sent once the same user signs in again, or dropped at sign-out.
                return
            } catch {
                // Offline or the server is down: try again later.
                do { try await sleep(Self.retryInterval) } catch { return }
            }
        }
    }

    private func deliver(_ draft: AnswerDraft) async throws -> Outcome {
        let output = try await session.client.questionsAnswer(path: .init(id: draft.questionID), body: .json(draft.request))
        switch output {
        case .ok(let ok): return .decided(try ok.body.json)
        case .conflict(let r): return .refused(AnswerRefusal(try? r.body.applicationProblemJson))
        case .forbidden(let r): return .refused(AnswerRefusal(try? r.body.applicationProblemJson))
        case .notFound(let r): return .refused(AnswerRefusal(try? r.body.applicationProblemJson))
        case .unprocessableContent(let r): return .refused(AnswerRefusal(try? r.body.applicationProblemJson))
        // Retrying the same request cannot fix these.
        case .badRequest(let r): return .refused(AnswerRefusal(try? r.body.applicationProblemJson))
        case .contentTooLarge(let r): return .refused(AnswerRefusal(try? r.body.applicationProblemJson))
        case .unauthorized: throw KomadoSession.Failure.signedOut
        default: throw Retry()
        }
    }

    struct Retry: Error {}
}

// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

public typealias Question = Components.Schemas.Question
public typealias Decision = Components.Schemas.Decision
public typealias Connection = Components.Schemas.Connection

/// What the app knows from the server, kept so it can be read offline (spec 7.1). Sync events are
/// applied in order; deleting a question on the server deletes it here too (spec 6.6).
public protocol LocalStore: Sendable {
    func cursor() async -> String?
    func apply(_ events: [Components.Schemas.V1_SyncEvent], cursor: String) async throws
    func questions() async -> [Question]
    func decision(for questionID: String) async -> Decision?
    func decisions() async -> [Decision]
    /// Keeps a question the app has just created, ahead of the sync that brings it.
    func remember(_ question: Question) async
    func connections() async -> [Connection]
}

/// The store in memory. The encrypted cache.db (D-046, D-069) replaces it once its storage is settled.
public actor MemoryLocalStore: LocalStore {
    private var storedCursor: String?
    private var questionsByID: [String: Question] = [:]
    private var decisionsByQuestion: [String: Decision] = [:]
    private var connectionsByID: [String: Connection] = [:]

    public init() {}

    public func cursor() -> String? { storedCursor }

    public func apply(_ events: [Components.Schemas.V1_SyncEvent], cursor: String) {
        for event in events {
            switch event {
            case .question(let changed):
                questionsByID[changed.question.id] = changed.question
            case .decision(let recorded):
                decisionsByQuestion[recorded.decision.questionId] = recorded.decision
            case .questionDeleted(let deleted):
                questionsByID[deleted.questionId] = nil
                decisionsByQuestion[deleted.questionId] = nil
            case .connection(let changed):
                connectionsByID[changed.connection.id] = changed.connection
            case .connectionRemoved(let removed):
                connectionsByID[removed.connectionId] = nil
            case .reply:
                // Replies arrive with clarification requests in v0.2 (T-076).
                break
            }
        }
        // The cursor moves only with the events it covers, so a crash replays rather than skips.
        storedCursor = cursor
    }

    public func questions() -> [Question] { Array(questionsByID.values) }
    public func decision(for questionID: String) -> Decision? { decisionsByQuestion[questionID] }
    public func decisions() -> [Decision] { Array(decisionsByQuestion.values) }
    public func remember(_ question: Question) { questionsByID[question.id] = question }
    public func connections() -> [Connection] { Array(connectionsByID.values) }
}

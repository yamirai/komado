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
    /// Keeps a decision the server has just accepted, and marks its question decided, ahead of the
    /// sync that brings both.
    func remember(_ decision: Decision) async
    func connections() async -> [Connection]
    /// Replaces every connection with the list from the server, read before a sync without a cursor.
    func replaceConnections(_ connections: [Connection]) async
    /// Clarification requests and supplements on a question, oldest first.
    func replies(for questionID: String) async -> [Components.Schemas.Reply]
    /// Drops everything synced and the cursor, so the next sync starts over without a cursor.
    func forgetSynced() async throws
}

/// The store in memory, for before sign-in, for when the encrypted cache (KomadoCache, D-091) cannot be opened, and for tests.
public actor MemoryLocalStore: LocalStore {
    private var storedCursor: String?
    private var questionsByID: [String: Question] = [:]
    private var decisionsByQuestion: [String: Decision] = [:]
    private var connectionsByID: [String: Connection] = [:]
    private var repliesByQuestion: [String: [Components.Schemas.Reply]] = [:]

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
                repliesByQuestion[deleted.questionId] = nil
                decisionsByQuestion[deleted.questionId] = nil
            case .connection(let changed):
                connectionsByID[changed.connection.id] = changed.connection
            case .connectionRemoved(let removed):
                connectionsByID[removed.connectionId] = nil
            case .reply(let added):
                var replies = repliesByQuestion[added.reply.questionId, default: []]
                replies.removeAll { $0.id == added.reply.id }
                replies.append(added.reply)
                repliesByQuestion[added.reply.questionId] = replies.sorted { $0.createdAt < $1.createdAt }
            }
        }
        // The cursor moves only with the events it covers, so a crash replays rather than skips.
        storedCursor = cursor
    }

    public func questions() -> [Question] { Array(questionsByID.values) }
    public func decision(for questionID: String) -> Decision? { decisionsByQuestion[questionID] }
    public func decisions() -> [Decision] { Array(decisionsByQuestion.values) }
    public func remember(_ question: Question) { questionsByID[question.id] = question }
    public func remember(_ decision: Decision) {
        decisionsByQuestion[decision.questionId] = decision
        questionsByID[decision.questionId]?.state = .init(.decided)
    }
    public func connections() -> [Connection] { Array(connectionsByID.values) }
    public func replaceConnections(_ connections: [Connection]) {
        connectionsByID = Dictionary(connections.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }
    public func replies(for questionID: String) -> [Components.Schemas.Reply] { repliesByQuestion[questionID] ?? [] }
    public func forgetSynced() {
        storedCursor = nil
        questionsByID = [:]
        decisionsByQuestion = [:]
        connectionsByID = [:]
        repliesByQuestion = [:]
    }
}

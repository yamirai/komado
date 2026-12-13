// SPDX-License-Identifier: Apache-2.0
import Foundation
import GRDB
import KomadoAPI
import KomadoCore

/// The local cache in one whole-file SQLCipher database (spec 7.1, D-046, D-091). It holds one
/// server's data for one user; opening it for anyone else empties it first. Reads decode `json`;
/// the columns beside it are written with each value but no query reads them.
public final class SQLCipherLocalStore: LocalStore {
    private let queue: DatabaseQueue
    /// Whose data this is; nil until the database has been opened for a user.
    public let userID: String?
    private static let encoder = JSONEncoder()
    private static let decoder = JSONDecoder()

    /// Opens or creates the database at `file` with `key`; throws when the key does not open it.
    /// Without `userID` it opens as the last user on `server` left it, before the server says who
    /// is signed in.
    public init(file: URL, key: Data, server: URL, userID: String? = nil) throws {
        var configuration = Configuration()
        configuration.prepareDatabase { db in try db.usePassphrase(key) }
        queue = try DatabaseQueue(path: file.path, configuration: configuration)
        try Self.migrator.migrate(queue)
        self.userID = try queue.write { db in
            let stored = try Self.meta(db, "user")
            let sameServer = try Self.meta(db, "server") == server.absoluteString
            if sameServer, userID == nil || userID == stored { return stored }
            for table in ["questions", "decisions", "connections", "replies", "meta"] {
                try db.execute(sql: "DELETE FROM \(table)")
            }
            try Self.setMeta(db, "server", server.absoluteString)
            if let userID { try Self.setMeta(db, "user", userID) }
            return userID
        }
    }

    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.execute(sql: """
                CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
                CREATE TABLE questions (
                    id TEXT PRIMARY KEY, state TEXT NOT NULL, title TEXT NOT NULL,
                    updated_at DATETIME NOT NULL, json BLOB NOT NULL);
                CREATE TABLE decisions (question_id TEXT PRIMARY KEY, decided_at DATETIME NOT NULL, json BLOB NOT NULL);
                CREATE TABLE connections (id TEXT PRIMARY KEY, json BLOB NOT NULL);
                CREATE TABLE replies (
                    id TEXT PRIMARY KEY, question_id TEXT NOT NULL, created_at DATETIME NOT NULL, json BLOB NOT NULL);
                CREATE INDEX replies_by_question ON replies (question_id, created_at);
                """)
        }
        return migrator
    }

    private static func meta(_ db: Database, _ key: String) throws -> String? {
        try String.fetchOne(db, sql: "SELECT value FROM meta WHERE key = ?", arguments: [key])
    }

    private static func setMeta(_ db: Database, _ key: String, _ value: String) throws {
        try db.execute(sql: "INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)", arguments: [key, value])
    }

    private static func save(_ question: Question, _ db: Database) throws {
        try db.execute(
            sql: "INSERT OR REPLACE INTO questions (id, state, title, updated_at, json) VALUES (?, ?, ?, ?, ?)",
            arguments: [question.id, question.state.rawValue, question.card.title, question.updatedAt, encoder.encode(question)]
        )
    }

    private static func save(_ decision: Decision, _ db: Database) throws {
        try db.execute(
            sql: "INSERT OR REPLACE INTO decisions (question_id, decided_at, json) VALUES (?, ?, ?)",
            arguments: [decision.questionId, decision.decidedAt, encoder.encode(decision)]
        )
    }

    private func read<T: Decodable>(_ type: T.Type, _ sql: String, _ arguments: StatementArguments = []) -> [T] {
        // A cache that cannot be read shows nothing; the next sync from a fresh cursor fills it.
        let rows = (try? queue.read { db in try Data.fetchAll(db, sql: sql, arguments: arguments) }) ?? []
        return rows.compactMap { try? Self.decoder.decode(T.self, from: $0) }
    }

    public func cursor() -> String? {
        try? queue.read { db in try Self.meta(db, "cursor") }
    }

    public func apply(_ events: [Components.Schemas.V1_SyncEvent], cursor: String) throws {
        // One transaction, so the cursor moves only with the events it covers.
        try queue.write { db in
            for event in events {
                switch event {
                case .question(let changed):
                    try Self.save(changed.question, db)
                case .decision(let recorded):
                    try Self.save(recorded.decision, db)
                case .questionDeleted(let deleted):
                    for table in ["replies", "decisions"] {
                        try db.execute(sql: "DELETE FROM \(table) WHERE question_id = ?", arguments: [deleted.questionId])
                    }
                    try db.execute(sql: "DELETE FROM questions WHERE id = ?", arguments: [deleted.questionId])
                case .connection(let changed):
                    try Self.saveConnection(changed.connection, db)
                case .connectionRemoved(let removed):
                    try db.execute(sql: "DELETE FROM connections WHERE id = ?", arguments: [removed.connectionId])
                case .reply(let added):
                    let reply = added.reply
                    try db.execute(
                        sql: "INSERT OR REPLACE INTO replies (id, question_id, created_at, json) VALUES (?, ?, ?, ?)",
                        arguments: [reply.id, reply.questionId, reply.createdAt, Self.encoder.encode(reply)]
                    )
                }
            }
            try Self.setMeta(db, "cursor", cursor)
            try Self.setMeta(db, "synced_at", String(Date().timeIntervalSince1970))
        }
    }

    /// When events were last applied, shown while the server cannot be reached.
    public func syncedAt() -> Date? {
        guard let stored = try? queue.read({ db in try Self.meta(db, "synced_at") }), let seconds = TimeInterval(stored) else {
            return nil
        }
        return Date(timeIntervalSince1970: seconds)
    }

    /// Keeps the signed-in user as /me returned it, to sign in from when the server cannot be reached;
    /// without it an offline launch shows the server as unreachable. Only the cache's own user is kept.
    public func saveMe(_ me: Components.Schemas.Me) {
        guard me.userId == userID, me != savedMe() else { return }
        try? queue.write { db in try Self.setMeta(db, "me", String(decoding: Self.encoder.encode(me), as: UTF8.self)) }
    }

    public func savedMe() -> Components.Schemas.Me? {
        guard let stored = try? queue.read({ db in try Self.meta(db, "me") }) else { return nil }
        return try? Self.decoder.decode(Components.Schemas.Me.self, from: Data(stored.utf8))
    }

    private static func saveConnection(_ connection: Connection, _ db: Database) throws {
        try db.execute(
            sql: "INSERT OR REPLACE INTO connections (id, json) VALUES (?, ?)",
            arguments: [connection.id, encoder.encode(connection)]
        )
    }

    public func questions() -> [Question] { read(Question.self, "SELECT json FROM questions") }

    public func decision(for questionID: String) -> Decision? {
        read(Decision.self, "SELECT json FROM decisions WHERE question_id = ?", [questionID]).first
    }

    public func decisions() -> [Decision] { read(Decision.self, "SELECT json FROM decisions") }

    public func remember(_ question: Question) {
        // Only a head start on the next sync, which brings the question anyway.
        try? queue.write { db in try Self.save(question, db) }
    }

    public func remember(_ decision: Decision) {
        try? queue.write { db in
            try Self.save(decision, db)
            let stored = try Data.fetchOne(db, sql: "SELECT json FROM questions WHERE id = ?", arguments: [decision.questionId])
            guard let stored, var question = try? Self.decoder.decode(Question.self, from: stored) else { return }
            question.state = .init(.decided)
            try Self.save(question, db)
        }
    }

    public func connections() -> [Connection] { read(Connection.self, "SELECT json FROM connections") }

    public func replaceConnections(_ connections: [Connection]) {
        // The list is read again by the next sync without a cursor if this write fails.
        try? queue.write { db in
            try db.execute(sql: "DELETE FROM connections")
            for connection in connections { try Self.saveConnection(connection, db) }
        }
    }

    public func forgetSynced() throws {
        try queue.write { db in
            for table in ["questions", "decisions", "connections", "replies"] {
                try db.execute(sql: "DELETE FROM \(table)")
            }
            try db.execute(sql: "DELETE FROM meta WHERE key = 'cursor'")
        }
    }

    public func replies(for questionID: String) -> [Components.Schemas.Reply] {
        read(Components.Schemas.Reply.self, "SELECT json FROM replies WHERE question_id = ? ORDER BY created_at", [questionID])
    }

    /// The SQLCipher version, or nil when the database is plain SQLite.
    public func cipherVersion() throws -> String? {
        try queue.read { db in try String.fetchOne(db, sql: "PRAGMA cipher_version") }
    }
}

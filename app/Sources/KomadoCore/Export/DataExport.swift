// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// The user's own data in one JSON file (D-084): the questions they are a party to, with their
/// replies, and the decisions on them, in the API's shapes.
public struct DataExport: Encodable, Sendable {
    public struct Entry: Encodable, Sendable {
        public let question: Question
        public let replies: [Components.Schemas.Reply]
        public let decision: Decision?
    }

    public let format = "komado-export/1"
    public let server: String
    public let userId: String
    public let exportedAt: Date
    public let questions: [Entry]

    /// What the store holds for the user, oldest question first; a question the user is not a
    /// party to is left out.
    public static func make(from store: any LocalStore, server: URL, me: String, now: Date) async -> DataExport {
        var entries: [Entry] = []
        let mine = await store.questions()
            .filter { $0.asker.userId == me || $0.recipient?.userId == me }
            .sorted { $0.createdAt < $1.createdAt }
        for question in mine {
            entries.append(Entry(
                question: question,
                replies: await store.replies(for: question.id),
                decision: await store.decision(for: question.id)
            ))
        }
        return DataExport(server: server.absoluteString, userId: me, exportedAt: now, questions: entries)
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    private enum CodingKeys: String, CodingKey {
        case format, server, userId, exportedAt, questions
    }
}

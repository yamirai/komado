// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// The inbox's sections (spec 7.2), computed from what the app has synced.
public enum Inbox {
    public enum Section: String, Sendable, CaseIterable {
        case toYou, fromYou, decisions
    }

    /// Questions waiting for the user: `blocking` first, then the longest waiting.
    public static func toYou(_ questions: [Question], me: String) -> [Question] {
        questions
            .filter { $0.recipient?.userId == me && QuestionHistory.isWaiting($0) }
            .sorted { a, b in
                let (ab, bb) = (a.card.urgency.known == .blocking, b.card.urgency.known == .blocking)
                return ab != bb ? ab : a.createdAt < b.createdAt
            }
    }

    /// The user's own questions: those with a clarification request first, then the newest.
    public static func fromYou(_ questions: [Question], me: String) -> [Question] {
        questions
            .filter { $0.asker.userId == me }
            .sorted { a, b in
                let (ac, bc) = (a.state.known == .clarifying, b.state.known == .clarifying)
                return ac != bc ? ac : a.createdAt > b.createdAt
            }
    }

    /// Past decisions, newest first.
    public static func decisions(_ decisions: [Decision]) -> [Decision] {
        decisions.sorted { $0.decidedAt > $1.decidedAt }
    }

    /// Connected users other than those excluded, by name; whom a question can be handed to.
    public static func connectedPeople(_ connections: [Connection], excluding: Set<String>) -> [Components.Schemas.UserSummary] {
        connections
            .filter { !excluding.contains($0.user.userId) }
            .map(\.user)
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    /// Local and server results together, each decision once, newest first.
    public static func merged(_ local: [Decision], _ remote: [Decision]) -> [Decision] {
        var seen = Set<String>()
        return decisions(local + remote).filter { seen.insert($0.id).inserted }
    }

    /// The decisions whose title or thread name contains the search text, in their given order.
    public static func search(_ decisions: [Decision], matching text: String) -> [Decision] {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return decisions }
        return decisions.filter {
            $0.card.title.localizedCaseInsensitiveContains(query) || $0.card.thread.title.localizedCaseInsensitiveContains(query)
        }
    }
}

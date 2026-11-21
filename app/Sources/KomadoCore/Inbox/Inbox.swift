// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// The inbox's sections (spec 7.2), computed from what the app has synced.
public enum Inbox {
    public enum Section: String, CaseIterable, Sendable {
        case toYou, fromYou, decisions
    }

    /// Questions waiting for the user: `blocking` first, then the longest waiting.
    public static func toYou(_ questions: [Question], me: String) -> [Question] {
        questions
            .filter { $0.recipient?.userId == me && [.open, .clarifying].contains($0.state) }
            .sorted { a, b in
                let (ab, bb) = (a.card.urgency == .blocking, b.card.urgency == .blocking)
                return ab != bb ? ab : a.createdAt < b.createdAt
            }
    }

    /// The user's own questions: those with a clarification request first, then the newest.
    public static func fromYou(_ questions: [Question], me: String) -> [Question] {
        questions
            .filter { $0.asker.userId == me }
            .sorted { a, b in
                let (ac, bc) = (a.state == .clarifying, b.state == .clarifying)
                return ac != bc ? ac : a.createdAt > b.createdAt
            }
    }

    /// Past decisions, newest first, matching the search text in the title or thread name.
    public static func decisions(_ decisions: [Decision], matching text: String = "") -> [Decision] {
        let query = text.trimmingCharacters(in: .whitespaces)
        return decisions
            .filter {
                query.isEmpty || $0.card.title.localizedCaseInsensitiveContains(query)
                    || $0.card.thread.title.localizedCaseInsensitiveContains(query)
            }
            .sorted { $0.decidedAt > $1.decidedAt }
    }
}

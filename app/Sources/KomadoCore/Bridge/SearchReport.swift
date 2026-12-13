// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// What komado_search tells Claude (spec 8.1, 8.2): past decisions matching the search, each written
/// by someone else and wrapped as data, and who to ask, most likely first.
public enum SearchReport {
    /// `decisions` is nil when the server could not be searched; the suggestions are local.
    /// Too many searches in the last hour (D-123); said instead of "could not be read".
    public static let rateLimited = "Past decisions could not be searched: too many searches in the last hour. Try again later."

    public static func render(
        decisions: [Decision]?,
        unavailable: String = "Past decisions could not be read now.",
        suggestions: [Components.Schemas.UserSummary]
    ) -> String {
        var parts: [String] = []
        guard let decisions else {
            parts.append(unavailable)
            parts.append(recipients(suggestions))
            return parts.joined(separator: "\n\n")
        }
        if decisions.isEmpty {
            parts.append("No past decisions match.")
        } else {
            parts.append("Past decisions, newest first:")
            for decision in decisions {
                let from = ServerText.handle(decision.decidedBy?.handle, missing: "(deleted account)")
                parts.append(KomadoMessage.wrap(StatusReport.answerText(decision), kind: .answer, from: from, via: ServerText.word(decision.via.rawValue)))
            }
        }
        parts.append(recipients(suggestions))
        return parts.joined(separator: "\n\n")
    }

    /// IDs only: they follow a fixed pattern, unlike display names, which people write freely.
    static func recipients(_ suggestions: [Components.Schemas.UserSummary]) -> String {
        guard !suggestions.isEmpty else { return "No recipient to suggest: connect with someone in the komado app first." }
        let names = suggestions.map { ServerText.handle($0.handle) }
        return "Suggested recipients, most likely first: " + names.joined(separator: ", ")
    }
}

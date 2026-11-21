// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// What komado_search tells Claude (spec 8.1, 8.2): past decisions matching the search, each written
/// by someone else and wrapped as data, and who to ask, most likely first.
public enum SearchReport {
    public static func render(decisions: [Decision], suggestions: [Components.Schemas.UserSummary]) -> String {
        var parts: [String] = []
        if decisions.isEmpty {
            parts.append("No past decisions match.")
        } else {
            parts.append("Past decisions, newest first:")
            for decision in decisions {
                let from = decision.decidedBy?.handle ?? "(deleted account)"
                parts.append(KomadoMessage.wrap(StatusReport.answerText(decision), kind: .answer, from: from, via: decision.via.rawValue))
            }
        }
        if suggestions.isEmpty {
            parts.append("No recipient to suggest: connect with someone in the komado app first.")
        } else {
            let names = suggestions.map { "\($0.handle) (\($0.displayName)\($0.away ? ", away" : ""))" }
            parts.append("Suggested recipients, most likely first: " + names.joined(separator: ", "))
        }
        return parts.joined(separator: "\n\n")
    }
}

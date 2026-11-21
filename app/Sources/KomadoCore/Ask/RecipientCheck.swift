// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// Who a question from Claude goes to (spec 8.2): the named recipient if they are a connection,
/// otherwise a refusal with close matches; with no name, the first suggestion.
public enum RecipientCheck {
    public enum Outcome: Equatable, Sendable {
        /// Send to this person; `chosen` when komado picked them because nobody was named.
        case send(Components.Schemas.UserSummary, chosen: Bool)
        /// Nobody named and nobody to suggest.
        case nobody
        /// The name is not a connection; these are close.
        case unknown(String, close: [Components.Schemas.UserSummary])
    }

    public static func resolve(
        _ to: String?,
        connections: [Components.Schemas.UserSummary],
        suggestions: [Components.Schemas.UserSummary]
    ) -> Outcome {
        let named = to?.trimmingCharacters(in: .whitespaces) ?? ""
        guard !named.isEmpty else {
            return suggestions.first.map { .send($0, chosen: true) } ?? .nobody
        }
        let wanted = RecipientSuggestions.normalized(named)
        if let match = connections.first(where: { $0.handle.lowercased() == wanted }) {
            return .send(match, chosen: false)
        }
        let bare = String(wanted.dropFirst())
        let close = connections.filter { person in
            let handle = String(person.handle.lowercased().dropFirst())
            return handle.contains(bare) || bare.contains(handle) || person.displayName.lowercased().contains(bare)
                || distance(handle, bare) <= 2
        }
        return .unknown(named, close: Array(close.prefix(5)))
    }

    /// Edit distance between two short IDs.
    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var previous = Array(0...b.count)
        for i in a.indices {
            var current = [i + 1]
            for j in b.indices {
                current.append(min(previous[j + 1] + 1, current[j] + 1, previous[j] + (a[i] == b[j] ? 0 : 1)))
            }
            previous = current
        }
        return previous[b.count]
    }
}

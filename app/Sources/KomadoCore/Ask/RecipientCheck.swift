// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// Who a question from Claude goes to (spec 8.2): the named recipient if they are a connection. A
/// card naming nobody is not sent; Claude is told the first suggestion, says to the engineer who it
/// will ask, and sends again naming them, so nobody is asked without the engineer knowing.
public enum RecipientCheck {
    public enum Outcome: Equatable, Sendable {
        case send(Components.Schemas.UserSummary)
        /// Nobody named; the first suggestion, if any, to propose.
        case unnamed(suggestion: Components.Schemas.UserSummary?)
        /// The name is not a connection; these are close.
        case unknown(String, close: [Components.Schemas.UserSummary])
    }

    public static func resolve(
        _ to: String?,
        connections: [Components.Schemas.UserSummary],
        suggestions: [Components.Schemas.UserSummary]
    ) -> Outcome {
        let named = to?.trimmingCharacters(in: .whitespaces) ?? ""
        let bare = String(RecipientSuggestions.normalized(named).dropFirst())
        guard !bare.isEmpty else { return .unnamed(suggestion: suggestions.first) }
        if let match = connections.first(where: { bareHandle($0) == bare }) { return .send(match) }
        return .unknown(named, close: Array(connections.filter { isClose($0, to: bare) }.prefix(5)))
    }

    /// What Claude is told when the card cannot be sent as it is.
    public static func explanation(_ outcome: Outcome) -> String? {
        switch outcome {
        case .send:
            return nil
        case .unnamed(let suggestion?):
            let handle = ServerText.handle(suggestion.handle)
            return "No recipient named. The first suggestion is \(handle). Tell the engineer"
                + " \"Asking \(handle)\", then send again with to set to \(handle)."
        case .unnamed(nil):
            return "No recipient named, and there is nobody to suggest: connect with someone in the komado app first."
        case .unknown(let named, let close):
            let hint = close.isEmpty ? " Use komado_search to see who to ask." : " Close matches: \(close.map { ServerText.handle($0.handle) }.joined(separator: ", "))."
            return "\(named) is not one of your connections.\(hint)"
        }
    }

    static func bareHandle(_ person: Components.Schemas.UserSummary) -> String {
        String(RecipientSuggestions.normalized(person.handle).dropFirst())
    }

    /// A connection whose ID or name contains the name, or whose ID is a typo away from it; short
    /// names allow fewer typos, so they do not match everyone.
    static func isClose(_ person: Components.Schemas.UserSummary, to bare: String) -> Bool {
        let handle = bareHandle(person)
        if bare.count >= 2, handle.contains(bare) || person.displayName.lowercased().contains(bare) { return true }
        return distance(handle, bare) <= (bare.count <= 4 ? 1 : 2)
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

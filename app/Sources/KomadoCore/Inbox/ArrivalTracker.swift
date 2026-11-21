// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Which questions are new for the user since the last sync round, to notify about (spec 7.1).
/// The first round after launch only records what is already there, and while the user is away
/// nothing is announced, then or later.
public struct ArrivalTracker: Sendable {
    private var seen: Set<String>?

    public init() {}

    public mutating func arrivals(in toYou: [Question], away: Bool) -> [Question] {
        defer { seen = Set(toYou.map(\.id)) }
        guard let seen, !away else { return [] }
        return toYou.filter { !seen.contains($0.id) }
    }
}

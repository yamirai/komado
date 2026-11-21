// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore
import Testing

private func waiting(_ id: String) -> Question {
    let at = Date(timeIntervalSince1970: 1_800_000_000)
    return Question(
        id: id, threadId: "thr_1", card: card(), state: .open, version: 1,
        asker: person("a"), recipient: person("me"), forwardedFrom: [], createdAt: at, updatedAt: at
    )
}

@Test func announcesOnlyQuestionsThatArriveWhileTheUserIsIn() {
    var tracker = ArrivalTracker()
    #expect(tracker.arrivals(in: [waiting("q1")], away: false).isEmpty)  // already there at launch
    #expect(tracker.arrivals(in: [waiting("q1"), waiting("q2")], away: false).map(\.id) == ["q2"])
    #expect(tracker.arrivals(in: [waiting("q2"), waiting("q3")], away: true).isEmpty)  // away
    #expect(tracker.arrivals(in: [waiting("q2"), waiting("q3")], away: false).isEmpty)  // not later either
    #expect(tracker.arrivals(in: [waiting("q4")], away: false).map(\.id) == ["q4"])
}

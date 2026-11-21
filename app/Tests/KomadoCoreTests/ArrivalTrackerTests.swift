// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore
import Testing

private func waiting(_ id: String) -> Question { question(id, at: 0) }

@Test func announcesOnlyQuestionsThatArriveWhileTheUserIsIn() {
    var tracker = ArrivalTracker()
    #expect(tracker.arrivals(in: [waiting("q1")], away: false).isEmpty)  // already there at launch
    #expect(tracker.arrivals(in: [waiting("q1"), waiting("q2")], away: false).map(\.id) == ["q2"])
    #expect(tracker.arrivals(in: [waiting("q2"), waiting("q3")], away: true).isEmpty)  // away
    #expect(tracker.arrivals(in: [waiting("q2"), waiting("q3")], away: false).isEmpty)  // not later either
    #expect(tracker.arrivals(in: [waiting("q4")], away: false).map(\.id) == ["q4"])
}

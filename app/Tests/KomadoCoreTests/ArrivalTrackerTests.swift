// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore
import Testing

private func waiting(_ id: String) -> Question { question(id, at: 0) }

@Test func announcesOnlyQuestionsThatArriveAfterLaunch() {
    var tracker = ArrivalTracker()
    #expect(tracker.arrivals(in: [waiting("q1")]).isEmpty)  // already there at launch
    #expect(tracker.arrivals(in: [waiting("q1"), waiting("q2")]).map(\.id) == ["q2"])
    #expect(tracker.arrivals(in: [waiting("q2"), waiting("q3")]).map(\.id) == ["q3"])
    #expect(tracker.arrivals(in: [waiting("q2"), waiting("q3")]).isEmpty)  // announced once
    #expect(tracker.arrivals(in: [waiting("q4")]).map(\.id) == ["q4"])
}

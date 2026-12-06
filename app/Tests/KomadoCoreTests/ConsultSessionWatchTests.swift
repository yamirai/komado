// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

@Test func consultSessionStopsAfterTwentyMinutesOfSilenceOrSevenDays() {
    let opened = Date(timeIntervalSince1970: 1_000_000)
    var watch = ConsultSessionWatch()
    #expect(watch.state(now: opened, listed: nil) == .notOpened)
    watch.openedAt = opened
    let expires = opened + 7 * 24 * 3600
    #expect(watch.state(now: opened + 19 * 60, listed: nil) == .running(expires: expires))
    #expect(watch.state(now: opened + 21 * 60, listed: true) == .stopped)
    watch.lastInboxCall = opened + 6 * 24 * 3600
    #expect(watch.state(now: opened + 6 * 24 * 3600 + 600, listed: true) == .running(expires: expires))
    #expect(watch.state(now: opened + 6 * 24 * 3600 + 600, listed: false) == .stopped)
    watch.lastInboxCall = expires
    #expect(watch.state(now: expires, listed: true) == .stopped)
}

@Test func findsTheConsultSessionAmongClaudeSessions() throws {
    let home = URL(fileURLWithPath: "/tmp/home/.komado", isDirectory: true)
    let listed = Data(#"[{"name":"komado","cwd":"/tmp/home/.komado","kind":"background","sessionId":"s1","state":"idle"},{"name":"work","cwd":"/tmp/p","sessionId":"s2"}]"#.utf8)
    #expect(ConsultSessionWatch.isListed(in: try #require(ClaudeSession.parse(listed)), directory: home))
    let elsewhere = Data(#"[{"name":"komado","cwd":"/tmp/p","kind":"background","sessionId":"s1"}]"#.utf8)
    #expect(!ConsultSessionWatch.isListed(in: try #require(ClaudeSession.parse(elsewhere)), directory: home))
    // A consult session that has not started a conversation yet is still there.
    let fresh = Data(#"[{"name":"komado","cwd":"/tmp/home/.komado","kind":"background","id":"bg_1"}]"#.utf8)
    #expect(ConsultSessionWatch.isListed(in: try #require(ClaudeSession.parse(fresh)), directory: home))
}

@Test func recordsSignsOfLifeFromTheConsultSessionOnly() throws {
    let defaults = try #require(UserDefaults(suiteName: "komado-watch-\(UUID().uuidString)"))
    let home = KomadoHome(root: URL(fileURLWithPath: "/tmp/home/.komado"))
    let opened = Date(timeIntervalSince1970: 1_000_000)
    ConsultSessionWatch.recordOpened(at: opened, in: defaults)
    ConsultSessionWatch.recordInboxCall(from: "/tmp/project", home: home, at: opened + 60, in: defaults)
    #expect(ConsultSessionWatch.load(from: defaults) == ConsultSessionWatch(openedAt: opened))
    ConsultSessionWatch.recordInboxCall(from: "/tmp/home/.komado/", home: home, at: opened + 120, in: defaults)
    #expect(ConsultSessionWatch.load(from: defaults).lastInboxCall == opened + 120)
}

@Test func noticesComeADayBeforeTheExpiryAndWhenItStopsOnceEach() throws {
    let defaults = try #require(UserDefaults(suiteName: "komado-notice-\(UUID().uuidString)"))
    let opened = Date(timeIntervalSince1970: 1_000_000)
    let expires = opened + 7 * 24 * 3600
    ConsultSessionWatch.recordOpened(at: opened, in: defaults)
    #expect(ConsultSessionWatch.takeNotice(for: .running(expires: expires), now: opened + 5 * 24 * 3600, in: defaults) == nil)
    #expect(ConsultSessionWatch.takeNotice(for: .running(expires: expires), now: expires - 3600, in: defaults) == .expiresSoon)
    #expect(ConsultSessionWatch.takeNotice(for: .running(expires: expires), now: expires - 60, in: defaults) == nil)
    #expect(ConsultSessionWatch.takeNotice(for: .stopped, now: expires, in: defaults) == .stopped)
    #expect(ConsultSessionWatch.takeNotice(for: .stopped, now: expires + 300, in: defaults) == nil)
    // Running again, a later stop is told again.
    #expect(ConsultSessionWatch.takeNotice(for: .running(expires: expires), now: expires - 30, in: defaults) == nil)
    #expect(ConsultSessionWatch.takeNotice(for: .stopped, now: expires + 600, in: defaults) == .stopped)
    // Opening it again starts over.
    ConsultSessionWatch.recordOpened(at: expires, in: defaults)
    #expect(ConsultSessionWatch.takeNotice(for: .stopped, now: expires + 3600, in: defaults) == .stopped)
}

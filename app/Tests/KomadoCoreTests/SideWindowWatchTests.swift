// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

@Test func sideWindowStopsAfterTwentyMinutesOfSilenceOrSevenDays() {
    let opened = Date(timeIntervalSince1970: 1_000_000)
    var watch = SideWindowWatch()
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

@Test func findsTheSideWindowAmongClaudeSessions() {
    let home = URL(fileURLWithPath: "/tmp/home/.komado", isDirectory: true)
    let listed = Data(#"[{"name":"komado","cwd":"/tmp/home/.komado","kind":"background","status":"idle"},{"name":"work","cwd":"/tmp/p"}]"#.utf8)
    #expect(SideWindowWatch.isListed(in: listed, directory: home) == true)
    let elsewhere = Data(#"[{"name":"komado","cwd":"/tmp/p","kind":"background"}]"#.utf8)
    #expect(SideWindowWatch.isListed(in: elsewhere, directory: home) == false)
    #expect(SideWindowWatch.isListed(in: Data("usage".utf8), directory: home) == nil)
}

@Test func recordsSignsOfLifeFromTheSideWindowOnly() throws {
    let defaults = try #require(UserDefaults(suiteName: "komado-watch-\(UUID().uuidString)"))
    let home = KomadoHome(root: URL(fileURLWithPath: "/tmp/home/.komado"))
    let opened = Date(timeIntervalSince1970: 1_000_000)
    SideWindowWatch.recordOpened(at: opened, in: defaults)
    SideWindowWatch.recordInboxCall(from: "/tmp/project", home: home, at: opened + 60, in: defaults)
    #expect(SideWindowWatch.load(from: defaults) == SideWindowWatch(openedAt: opened))
    SideWindowWatch.recordInboxCall(from: "/tmp/home/.komado/", home: home, at: opened + 120, in: defaults)
    #expect(SideWindowWatch.load(from: defaults).lastInboxCall == opened + 120)
}

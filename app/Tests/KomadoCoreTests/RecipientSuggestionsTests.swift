// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore
import Testing

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func sentTo(_ recipient: String, daysAgo: Double, thread: String = "thr_other") -> Question {
    var asked = question("q-\(recipient)-\(daysAgo)", from: "me", to: recipient, at: 0)
    asked.createdAt = now - daysAgo * 24 * 60 * 60
    asked.threadId = thread
    return asked
}

@Test func ranksThreadAudienceFrequentAndFavorites() {
    let people = ["sato", "suzuki", "tanaka", "ito", "kato"].map(person)
    let sent = [
        sentTo("ito", daysAgo: 1), sentTo("ito", daysAgo: 2), sentTo("ito", daysAgo: 3),
        sentTo("kato", daysAgo: 90), sentTo("kato", daysAgo: 91), sentTo("kato", daysAgo: 92), sentTo("kato", daysAgo: 93),
        sentTo("tanaka", daysAgo: 10, thread: "thr_1"),
    ]
    let ranked = RecipientSuggestions.rank(
        threadID: "thr_1",
        topic: "design",
        audience: ["default": "@sato", "design": "@suzuki"],
        sent: sent,
        favorites: ["kato", "nobody"],
        connections: people,
        now: now
    )
    // Thread first, then the topic's and the default audience, then frequency (recent counts more).
    #expect(ranked.map(\.userId) == ["tanaka", "suzuki", "sato", "ito", "kato"])
}

@Test func suggestsOnlyConnectedUsers() {
    let ranked = RecipientSuggestions.rank(
        threadID: nil, topic: nil, audience: ["default": "@gone"], sent: [sentTo("left", daysAgo: 1)],
        favorites: ["stranger"], connections: [person("sato")], now: now
    )
    #expect(ranked.isEmpty)
}

@Test func readsTheNearestProjectAudience() throws {
    let repo = FileManager.default.temporaryDirectory.appending(path: "komado-repo-\(UUID().uuidString)")
    let nested = repo.appending(path: "app/Sources")
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: repo.appending(path: ".git"), withIntermediateDirectories: true)
    try Data("[audience]\ndefault = \"@sato\"\ndesign = \"@suzuki\"\n".utf8).write(to: repo.appending(path: ".komado.toml"))
    #expect(ProjectAudience.load(from: nested) == ["default": "@sato", "design": "@suzuki"])
    #expect(ProjectAudience.parse("not toml [") == [:])
}

@Test func matchesAudienceIDsLooselyAndIgnoresCancelledQuestions() {
    var cancelled = sentTo("ito", daysAgo: 1)
    cancelled.state = .init(.cancelled)
    let ranked = RecipientSuggestions.rank(
        threadID: nil, topic: nil, audience: ["default": "SATO"], sent: [cancelled],
        favorites: [], connections: [person("sato"), person("ito")], now: now
    )
    #expect(ranked.map(\.userId) == ["sato"])
}

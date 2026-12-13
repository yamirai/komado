// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCache
import KomadoCore
import Testing

private let server = URL(string: "https://komado.example.com")!
private let key = Data(repeating: 7, count: 32)

private func person(_ id: String) -> String {
    #"{"userId":"\#(id)","handle":"@\#(id)","displayName":"\#(id)"}"#
}

private func questionEvent(_ id: String, title: String = "Q") -> String {
    #"{"type":"question","at":"2026-11-21T00:00:00Z","question":{"id":"\#(id)","threadId":"thr_1","card":{"kind":"open","thread":{"title":"t"},"title":"\#(title)","summary":"s","to":"@b_user","urgency":"soon"},"state":"open","version":1,"asker":\#(person("usr_a")),"createdAt":"2026-11-21T00:00:00Z","updatedAt":"2026-11-21T00:00:00Z"}}"#
}

private func replyEvent(_ id: String, question: String, minute: Int) -> String {
    #"{"type":"reply","at":"2026-11-21T00:0\#(minute):00Z","reply":{"id":"\#(id)","questionId":"\#(question)","kind":"clarification","author":\#(person("usr_b")),"body":"\#(id)","createdAt":"2026-11-21T00:0\#(minute):00Z"}}"#
}

private func connectionJSON(_ id: String) -> String {
    #"{"id":"\#(id)","user":\#(person("usr_c")),"createdAt":"2026-08-01T00:00:00Z"}"#
}

private func events(_ items: String...) throws -> [Components.Schemas.V1_SyncEvent] {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode([Components.Schemas.V1_SyncEvent].self, from: Data("[\(items.joined(separator: ","))]".utf8))
}

private func connection(_ id: String) throws -> Connection {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(Connection.self, from: Data(connectionJSON(id).utf8))
}

/// A fresh directory for one test's cache file.
private func cacheFile() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appending(path: "komado-cache-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory.appending(path: "cache.db")
}

private final class MemoryKeyItem: CacheKeyItem, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Data?

    init(_ stored: Data? = nil) { self.stored = stored }
    func read() throws -> Data? { lock.withLock { stored } }
    func write(_ data: Data) throws { lock.withLock { stored = data } }
    func delete() throws { lock.withLock { stored = nil } }
}

@Test func isASQLCipherDatabaseThatOtherKeysCannotOpen() throws {
    let file = try cacheFile()
    let store = try SQLCipherLocalStore(file: file, key: key, server: server, userID: "usr_a")
    #expect(try store.cipherVersion() != nil)

    let header = try FileHandle(forReadingFrom: file).read(upToCount: 16)
    #expect(header != Data("SQLite format 3\0".utf8))
    #expect(throws: (any Error).self) {
        try SQLCipherLocalStore(file: file, key: Data(repeating: 8, count: 32), server: server, userID: "usr_a")
    }
}

@Test func keepsEverythingAcrossAReopen() async throws {
    let file = try cacheFile()
    let store = try SQLCipherLocalStore(file: file, key: key, server: server, userID: "usr_a")
    try await store.apply(
        events(questionEvent("qst_1"), replyEvent("rep_1", question: "qst_1", minute: 1)),
        cursor: "5"
    )
    await store.replaceConnections([try connection("con_1")])

    let reopened = try SQLCipherLocalStore(file: file, key: key, server: server, userID: "usr_a")
    #expect(await reopened.cursor() == "5")
    #expect(await reopened.questions().map(\.id) == ["qst_1"])
    #expect(await reopened.replies(for: "qst_1").map(\.id) == ["rep_1"])
    #expect(await reopened.connections().map(\.id) == ["con_1"])
}

@Test func forgetsWhatItSyncedButNotWhoItIsFor() async throws {
    let file = try cacheFile()
    let store = try SQLCipherLocalStore(file: file, key: key, server: server, userID: "usr_a")
    try await store.apply(
        events(questionEvent("qst_1"), replyEvent("rep_1", question: "qst_1", minute: 1)),
        cursor: "5.1800000000000"
    )
    await store.replaceConnections([try connection("con_1")])

    try await store.forgetSynced()

    let reopened = try SQLCipherLocalStore(file: file, key: key, server: server)
    #expect(await reopened.cursor() == nil)
    #expect(await reopened.questions().isEmpty)
    #expect(await reopened.replies(for: "qst_1").isEmpty)
    #expect(await reopened.connections().isEmpty)
    #expect(reopened.userID == "usr_a")
}

@Test func emptiesItselfForAnotherUserOrServer() async throws {
    let file = try cacheFile()
    let store = try SQLCipherLocalStore(file: file, key: key, server: server, userID: "usr_a")
    try await store.apply(events(questionEvent("qst_1")), cursor: "5")

    let other = try SQLCipherLocalStore(file: file, key: key, server: server, userID: "usr_b")
    #expect(await other.cursor() == nil)
    #expect(await other.questions().isEmpty)
    let elsewhere = try SQLCipherLocalStore(file: file, key: key, server: URL(string: "https://other.example.com")!, userID: "usr_b")
    #expect(await elsewhere.cursor() == nil)
}

@Test func appliesEventsLikeTheServerSays() async throws {
    let store = try SQLCipherLocalStore(file: try cacheFile(), key: key, server: server, userID: "usr_a")
    try await store.apply(
        events(
            questionEvent("qst_1", title: "first"),
            questionEvent("qst_1", title: "changed"),
            replyEvent("rep_2", question: "qst_1", minute: 2),
            replyEvent("rep_1", question: "qst_1", minute: 1),
            #"{"type":"connection","at":"2026-11-21T00:00:00Z","connection":\#(connectionJSON("con_1"))}"#,
            #"{"type":"connection","at":"2026-11-21T00:00:00Z","connection":\#(connectionJSON("con_2"))}"#,
            #"{"type":"connection_removed","at":"2026-11-21T00:00:01Z","connectionId":"con_1"}"#
        ),
        cursor: "3"
    )
    #expect(await store.questions().map(\.card.title) == ["changed"])
    #expect(await store.replies(for: "qst_1").map(\.id) == ["rep_1", "rep_2"])
    #expect(await store.connections().map(\.id) == ["con_2"])

    try await store.apply(
        events(#"{"type":"question_deleted","at":"2026-11-21T00:05:00Z","questionId":"qst_1"}"#),
        cursor: "4"
    )
    #expect(await store.questions().isEmpty)
    #expect(await store.replies(for: "qst_1").isEmpty)
    #expect(await store.cursor() == "4")

    await store.replaceConnections([try connection("con_3")])
    #expect(await store.connections().map(\.id) == ["con_3"])
}

@Test func createsTheKeyOnFirstUseAndRemovesItWithTheFile() throws {
    let file = try cacheFile()
    let item = MemoryKeyItem()
    _ = try LocalCache.open(file: file, server: server, userID: "usr_a", keyItem: item)
    #expect(try item.read()?.count == 32)
    #expect(FileManager.default.fileExists(atPath: file.path))

    try LocalCache.remove(file: file, keyItem: item)
    #expect(try item.read() == nil)
    #expect(!FileManager.default.fileExists(atPath: file.path))
}

@Test func replacesACacheItsKeyCannotOpen() async throws {
    let file = try cacheFile()
    let old = try SQLCipherLocalStore(file: file, key: Data(repeating: 1, count: 32), server: server, userID: "usr_a")
    try await old.apply(events(questionEvent("qst_1")), cursor: "5")

    let store = try LocalCache.open(file: file, server: server, userID: "usr_a", keyItem: MemoryKeyItem(key))
    #expect(await store.cursor() == nil)
    #expect(await store.questions().isEmpty)
}

@Test func opensAsTheLastUserOnTheSameServerBeforeTheServerIsReached() async throws {
    let file = try cacheFile()
    let store = try SQLCipherLocalStore(file: file, key: key, server: server, userID: "usr_a")
    try await store.apply(events(questionEvent("qst_1")), cursor: "5")
    let me = Components.Schemas.Me(userId: "usr_a", handle: "@a_user", displayName: "A")
    store.saveMe(me)
    // Only the user the cache belongs to is kept.
    store.saveMe(.init(userId: "usr_b", handle: "@b_user"))

    let last = try SQLCipherLocalStore(file: file, key: key, server: server)
    #expect(last.userID == "usr_a")
    #expect(last.savedMe() == me)
    #expect(last.syncedAt() != nil)
    #expect(await last.questions().map(\.id) == ["qst_1"])

    let elsewhere = try SQLCipherLocalStore(file: file, key: key, server: URL(string: "https://other.example.com")!)
    #expect(elsewhere.userID == nil)
    #expect(elsewhere.savedMe() == nil)
    #expect(elsewhere.syncedAt() == nil)
    #expect(await elsewhere.questions().isEmpty)
}

@Test func opensNoLastCacheWithoutAKey() throws {
    let file = try cacheFile()
    #expect(LocalCache.openLast(file: file, server: server, keyItem: MemoryKeyItem()) == nil)
    #expect(!FileManager.default.fileExists(atPath: file.path))
    _ = try LocalCache.open(file: file, server: server, userID: "usr_a", keyItem: MemoryKeyItem(key))
    #expect(LocalCache.openLast(file: file, server: server, keyItem: MemoryKeyItem(key))?.userID == "usr_a")
}

@Test func keepsADecisionTheServerJustAcceptedAndMarksItsQuestionDecided() async throws {
    let store = try SQLCipherLocalStore(file: try cacheFile(), key: key, server: server, userID: "usr_a")
    try store.apply(try events(questionEvent("qst_1")), cursor: "1")
    let asked = try #require(store.questions().first)
    let decidedBy = try JSONDecoder().decode(Components.Schemas.UserSummary.self, from: Data(person("usr_b").utf8))

    store.remember(Decision(id: "dcs_1", questionId: "qst_1", card: asked.card, via: .init(.app), decidedBy: decidedBy, decidedAt: Date()))

    #expect(store.questions().map(\.state) == [.init(.decided)])
    #expect(store.decision(for: "qst_1")?.id == "dcs_1")
}

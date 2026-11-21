// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

private let question = """
{"type":"question","at":"2026-11-21T00:00:00Z","question":{"id":"qst_01J0000000000000000000000","threadId":"thr_01J0000000000000000000000","card":{"kind":"open","thread":{"title":"t"},"title":"Q","summary":"s","to":"@b_user","urgency":"soon"},"state":"open","version":1,"asker":{"userId":"usr_01J0000000000000000000000","handle":"@a_user","displayName":"A","away":false},"forwardedFrom":[],"createdAt":"2026-11-21T00:00:00Z","updatedAt":"2026-11-21T00:00:00Z"}}
"""

private func session(_ transport: MockTransport) -> KomadoSession {
    KomadoSession(
        serverURL: URL(string: "https://komado.example.com")!,
        transport: transport,
        store: MemoryTokenStore(StoredTokens(accessToken: "a", refreshToken: "r", accessExpiresAt: .distantFuture))
    )
}

@Test func readsEveryWaitingPageAndKeepsTheCursor() async throws {
    let pages = PageQueue([
        #"{"events":[\#(question)],"cursor":"5","hasMore":true}"#,
        #"{"events":[{"type":"question_deleted","at":"2026-11-21T00:00:01Z","questionId":"qst_01J0000000000000000000000"}],"cursor":"6","hasMore":false}"#,
    ])
    let paged = MockTransport { _, _ in (200, pages.next()) }
    let store = MemoryLocalStore()
    let engine = SyncEngine(session: session(paged), store: store, isForeground: { true })

    try await engine.syncNow()

    #expect(await store.cursor() == "6")
    #expect(await store.questions().isEmpty)  // created, then deleted on the server
    let cursors = paged.sent.map { $0.request.path ?? "" }
    #expect(cursors == ["/v1/sync", "/v1/sync?cursor=5"])
}

@Test func keepsQuestionsAndConnectionsUntilTheServerRemovesThem() async throws {
    let paged = MockTransport { _, _ in
        (200, #"{"events":[\#(question),{"type":"connection_removed","at":"2026-11-21T00:00:02Z","connectionId":"con_01J0000000000000000000000"}],"cursor":"9","hasMore":false}"#)
    }
    let store = MemoryLocalStore()
    try await SyncEngine(session: session(paged), store: store, isForeground: { true }).syncNow()
    #expect(await store.questions().map(\.id) == ["qst_01J0000000000000000000000"])
    #expect(await store.connections().isEmpty)
}

@Test func waitsThirtySecondsInFrontAndAMinuteBehind() async throws {
    let paged = MockTransport { _, _ in (200, #"{"events":[],"cursor":"1","hasMore":false}"#) }
    let waits = Recorder()
    let foreground = Flag(true)
    let engine = SyncEngine(
        session: session(paged),
        store: MemoryLocalStore(),
        isForeground: { foreground.value },
        sleep: { duration in
            waits.add(duration)
            if waits.count == 1 { foreground.value = false }
            if waits.count >= 2 { throw CancellationError() }
        }
    )
    await engine.start()
    for _ in 0..<100 where waits.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
    #expect(waits.values == [.seconds(30), .seconds(60)])
    await engine.stop()
}

private final class PageQueue: @unchecked Sendable {
    private var pages: [String]
    private let lock = NSLock()
    init(_ pages: [String]) { self.pages = pages }
    func next() -> String { lock.withLock { pages.removeFirst() } }
}

private final class Recorder: @unchecked Sendable {
    private var items: [Duration] = []
    private let lock = NSLock()
    func add(_ d: Duration) { lock.withLock { items.append(d) } }
    var values: [Duration] { lock.withLock { items } }
    var count: Int { values.count }
}

private final class Flag: @unchecked Sendable {
    private var stored: Bool
    private let lock = NSLock()
    init(_ value: Bool) { stored = value }
    var value: Bool {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

// SPDX-License-Identifier: Apache-2.0
import Foundation
import HTTPTypes
import KomadoCore
import OpenAPIRuntime
import Testing

private let question = """
{"type":"question","at":"2026-11-21T00:00:00Z","question":{"id":"qst_01J0000000000000000000000","threadId":"thr_01J0000000000000000000000","card":{"kind":"open","thread":{"title":"t"},"title":"Q","summary":"s","to":"@b_user","urgency":"soon"},"state":"open","version":1,"asker":{"userId":"usr_01J0000000000000000000000","handle":"@a_user","displayName":"A"},"createdAt":"2026-11-21T00:00:00Z","updatedAt":"2026-11-21T00:00:00Z"}}
"""

private let listOperation = "Connections_list"
private let noConnections = #"{"connections":[]}"#
private let connection = #"{"id":"con_01J0000000000000000000000","user":{"userId":"usr_c","handle":"@c_user","displayName":"C"},"createdAt":"2026-08-01T00:00:00Z"}"#

@Test func readsEveryWaitingPageAndKeepsTheCursor() async throws {
    let pages = Locked([
        #"{"events":[\#(question)],"cursor":"5","hasMore":true}"#,
        #"{"events":[{"type":"question_deleted","at":"2026-11-21T00:00:01Z","questionId":"qst_01J0000000000000000000000"}],"cursor":"6","hasMore":false}"#,
    ])
    let paged = MockTransport { op, _ in op == listOperation ? (200, noConnections) : (200, pages.withLock { $0.removeFirst() }) }
    let store = MemoryLocalStore()
    let engine = SyncEngine(session: signedInSession(paged), store: store, isForeground: { true })

    try await engine.syncNow()

    #expect(await store.cursor() == "6")
    #expect(await store.questions().isEmpty)  // created, then deleted on the server
    let paths = paged.sent.map { $0.request.path ?? "" }
    #expect(paths == ["/v1/connections", "/v1/sync", "/v1/sync?cursor=5"])
}

@Test func readsDatesWithMillisecondsAsTheServerWritesThem() async throws {
    func withMilliseconds(_ json: String) -> String { json.replacingOccurrences(of: ":00Z\"", with: ":00.885Z\"") }
    let list = withMilliseconds(#"{"connections":[\#(connection)]}"#)
    let page = withMilliseconds(#"{"events":[\#(question)],"cursor":"3","hasMore":false}"#)
    let paged = MockTransport { op, _ in op == listOperation ? (200, list) : (200, page) }
    let store = MemoryLocalStore()
    try await SyncEngine(session: signedInSession(paged), store: store, isForeground: { true }).syncNow()
    let created = try #require(await store.questions().first?.createdAt)
    #expect(created.timeIntervalSince1970.truncatingRemainder(dividingBy: 1) > 0.88)
    #expect(await store.connections().map(\.id) == ["con_01J0000000000000000000000"])
}

@Test func reportsARoundAskedForByAnActionLikeAPeriodicOne() async throws {
    let paged = MockTransport { op, _ in
        op == listOperation ? (200, noConnections) : (200, #"{"events":[],"cursor":"1","hasMore":false}"#)
    }
    let reports = Locked(0)
    let engine = SyncEngine(
        session: signedInSession(paged),
        store: MemoryLocalStore(),
        isForeground: { true },
        onRound: { _ in reports.withLock { $0 += 1 } }
    )
    try await engine.syncNow()
    #expect(reports.value == 1)
}

@Test func keepsQuestionsAndConnectionsUntilTheServerRemovesThem() async throws {
    let paged = MockTransport { op, _ in
        op == listOperation ? (200, noConnections) : (200, #"{"events":[\#(question),{"type":"connection_removed","at":"2026-11-21T00:00:02Z","connectionId":"con_01J0000000000000000000000"}],"cursor":"9","hasMore":false}"#)
    }
    let store = MemoryLocalStore()
    try await SyncEngine(session: signedInSession(paged), store: store, isForeground: { true }).syncNow()
    #expect(await store.questions().map(\.id) == ["qst_01J0000000000000000000000"])
    #expect(await store.connections().isEmpty)
}

@Test func waitsThirtySecondsInFrontAndAMinuteBehind() async throws {
    let paged = MockTransport { op, _ in
        op == listOperation ? (200, noConnections) : (200, #"{"events":[],"cursor":"1","hasMore":false}"#)
    }
    let waits = Locked<[Duration]>([])
    let foreground = Locked(true)
    let engine = SyncEngine(
        session: signedInSession(paged),
        store: MemoryLocalStore(),
        isForeground: { foreground.value },
        sleep: { duration in
            let count = waits.withLock { $0.append(duration); return $0.count }
            if count == 1 { foreground.value = false }
            if count >= 2 { throw CancellationError() }
        }
    )
    await engine.start()
    for _ in 0..<100 where waits.value.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
    #expect(waits.value == [.seconds(30), .seconds(60)])
    await engine.stop()
}


@Test func stopsAPageLoopThatDoesNotMove() async throws {
    let paged = MockTransport { _, _ in (200, #"{"events":[],"cursor":"7","hasMore":true}"#) }
    let store = MemoryLocalStore()
    await store.apply([], cursor: "7")
    try await SyncEngine(session: signedInSession(paged), store: store, isForeground: { true }).syncNow()
    #expect(paged.sent.count == 1)
}

@Test func stopsAndReportsWhenSignedOut() async throws {
    let transport = MockTransport { _, _ in (401, problem(401, "invalid_grant")) }
    let expired = Date(timeIntervalSince1970: 1_800_000_000)
    let session = signedInSession(
        transport,
        store: MemoryTokenStore(StoredTokens(accessToken: "a", refreshToken: "r", accessExpiresAt: expired)),
        now: { expired }
    )
    let reports = Locked<[Bool]>([])
    let engine = SyncEngine(
        session: session,
        store: MemoryLocalStore(),
        isForeground: { true },
        sleep: { _ in },
        onRound: { error in reports.withLock { $0.append(error.map(KomadoSession.requiresSignIn) ?? false) } }
    )
    await engine.start()
    for _ in 0..<100 where reports.value.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
    try await Task.sleep(for: .milliseconds(50))
    #expect(reports.value == [true])
}

private func replyEvent(_ id: String, minute: Int) -> String {
    #"{"type":"reply","at":"2026-11-21T00:0\#(minute):00Z","reply":{"id":"\#(id)","questionId":"qst_01J0000000000000000000000","kind":"clarification","author":{"userId":"usr_b","handle":"@b_user","displayName":"B"},"body":"\#(id)","createdAt":"2026-11-21T00:0\#(minute):00Z"}}"#
}

// Kinds of events and values added in a later version of v1 must not stop the sync (D-129).
@Test func skipsEventsOfAKindItDoesNotKnowAndKeepsNewValues() async throws {
    let later = question.replacingOccurrences(of: #""state":"open""#, with: #""state":"archived""#)
        .replacingOccurrences(of: #""kind":"open""#, with: #""kind":"poll""#)
    let pages = Locked([
        #"{"events":[{"type":"reaction","at":"2026-11-21T00:00:00Z","emoji":"+1"},\#(later)],"cursor":"2","hasMore":false}"#
    ])
    let paged = MockTransport { op, _ in op == listOperation ? (200, noConnections) : (200, pages.withLock { $0.removeFirst() }) }
    let store = MemoryLocalStore()
    let engine = SyncEngine(session: signedInSession(paged), store: store, isForeground: { true })

    try await engine.syncNow()

    #expect(await store.cursor() == "2")
    let kept = try #require(await store.questions().first)
    #expect(kept.state.known == nil && kept.state.rawValue == "archived")
    #expect(kept.card.kind.rawValue == "poll")
}

// A cursor older than the server's retention may hide deleted questions, so the app starts over (D-133).
@Test func startsOverWhenTheServerRefusesTheCursor() async throws {
    for refusal in [
        (410, #"{"type":"about:blank","title":"x","status":410,"code":"cursor_expired"}"#),
        (422, #"{"type":"about:blank","title":"x","status":422,"code":"invalid_cursor"}"#),
    ] {
        let store = MemoryLocalStore()
        try await store.apply([], cursor: "7.1800000000000")
        await store.remember(question("qst_stale", at: 0))
        let pages = Locked([refusal, (200, #"{"events":[],"cursor":"9.1800000000000","hasMore":false}"#)])
        let transport = MockTransport { op, _ in op == listOperation ? (200, noConnections) : pages.withLock { $0.removeFirst() } }
        let engine = SyncEngine(session: signedInSession(transport), store: store, isForeground: { true })

        try await engine.syncNow()

        #expect(await store.questions().isEmpty)
        #expect(await store.cursor() == "9.1800000000000")
        let paths = transport.sent.map { $0.request.path ?? "" }
        #expect(paths == ["/v1/sync?cursor=7.1800000000000", "/v1/connections", "/v1/sync"])
    }
}

@Test func startsOverOnlyOnceInARound() async throws {
    let expired = (410, #"{"type":"about:blank","title":"x","status":410,"code":"cursor_expired"}"#)
    let pages = Locked([expired, (200, #"{"events":[],"cursor":"8.1800000000000","hasMore":true}"#), expired])
    let transport = MockTransport { op, _ in op == listOperation ? (200, noConnections) : pages.withLock { $0.removeFirst() } }
    let store = MemoryLocalStore()
    try await store.apply([], cursor: "7.1800000000000")
    let engine = SyncEngine(session: signedInSession(transport), store: store, isForeground: { true })

    await #expect(throws: SyncEngine.CursorRefused.self) { try await engine.syncNow() }
    #expect(transport.sent.count == 4)
}

@Test func keepsRepliesFromSyncInOrderAndDropsThemWithTheirQuestion() async throws {
    let pages = Locked([
        #"{"events":[\#(question),\#(replyEvent("rep_2", minute: 2)),\#(replyEvent("rep_1", minute: 1))],"cursor":"3","hasMore":false}"#,
        #"{"events":[{"type":"question_deleted","at":"2026-11-21T00:05:00Z","questionId":"qst_01J0000000000000000000000"}],"cursor":"4","hasMore":false}"#,
    ])
    let paged = MockTransport { op, _ in op == listOperation ? (200, noConnections) : (200, pages.withLock { $0.removeFirst() }) }
    let store = MemoryLocalStore()
    let engine = SyncEngine(session: signedInSession(paged), store: store, isForeground: { true })
    try await engine.syncNow()
    #expect(await store.replies(for: "qst_01J0000000000000000000000").map(\.id) == ["rep_1", "rep_2"])
    try await engine.syncNow()
    #expect(await store.replies(for: "qst_01J0000000000000000000000").isEmpty)
}

@Test func readsTheConnectionListOnlyWhenSyncingWithoutACursor() async throws {
    let paged = MockTransport { op, _ in
        op == listOperation
            ? (200, #"{"connections":[\#(connection)]}"#)
            : (200, #"{"events":[],"cursor":"2","hasMore":false}"#)
    }
    let store = MemoryLocalStore()
    let engine = SyncEngine(session: signedInSession(paged), store: store, isForeground: { true })
    try await engine.syncNow()
    try await engine.syncNow()
    #expect(await store.connections().map(\.id) == ["con_01J0000000000000000000000"])
    #expect(paged.sent.filter { $0.operationID == listOperation }.count == 1)
}

/// Holds requests until `release()`, so a test can stop the engine in the middle of a round;
/// after that every request goes through at once.
private final class HeldTransport: ClientTransport, @unchecked Sendable {
    let inner: MockTransport
    let started = AsyncStream<Void>.makeStream()
    private let released = AsyncStream<Void>.makeStream()
    private let isReleased = Locked(false)

    init(_ inner: MockTransport) { self.inner = inner }

    func release() {
        isReleased.value = true
        released.continuation.yield()
    }

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
        started.continuation.yield()
        if !isReleased.value { for await _ in released.stream { break } }
        return try await inner.send(request, body: body, baseURL: baseURL, operationID: operationID)
    }
}

@Test func stopsARoundUnderWayBeforeItWrites() async throws {
    let paged = MockTransport { op, _ in op == listOperation ? (200, #"{"connections":[\#(connection)]}"#) : (200, #"{"events":[],"cursor":"5","hasMore":false}"#) }
    let held = HeldTransport(paged)
    let store = MemoryLocalStore()
    let session = KomadoSession(
        serverURL: exampleServer, transport: held,
        store: MemoryTokenStore(StoredTokens(accessToken: "a", refreshToken: "r", accessExpiresAt: .distantFuture))
    )
    let engine = SyncEngine(session: session, store: store, isForeground: { true })
    let round = Task { try await engine.syncNow() }
    for await _ in held.started.stream { break }
    await engine.stop()
    held.release()
    _ = await round.result
    #expect(await store.connections().isEmpty)
    #expect(await store.cursor() == nil)
}

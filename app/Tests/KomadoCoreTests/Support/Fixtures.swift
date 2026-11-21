// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore

let exampleServer = URL(string: "https://komado.example.com")!

/// A value shared between a test and the closures it hands to the code under test.
final class Locked<Value>: @unchecked Sendable {
    private var stored: Value
    private let lock = NSLock()

    init(_ value: Value) { stored = value }

    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }

    @discardableResult
    func withLock<T>(_ body: (inout Value) -> T) -> T { lock.withLock { body(&stored) } }
}

/// A session against the example server, signed in with tokens that do not expire unless given.
func signedInSession(
    _ transport: MockTransport,
    store: MemoryTokenStore = MemoryTokenStore(StoredTokens(accessToken: "a", refreshToken: "r", accessExpiresAt: .distantFuture)),
    now: @escaping @Sendable () -> Date = Date.init
) -> KomadoSession {
    KomadoSession(serverURL: exampleServer, transport: transport, store: store, now: now)
}

/// Defaults of their own for one test, so tests never read or change the app's.
func freshDefaults() -> UserDefaults {
    let name = "KomadoCoreTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

/// A Problem Details body as the server sends it.
func problem(_ status: Int, _ code: String) -> String {
    #"{"type":"about:blank","title":"x","status":\#(status),"code":"\#(code)"}"#
}

func person(_ id: String) -> Components.Schemas.UserSummary {
    .init(userId: id, handle: "@\(id)", displayName: id, away: false)
}

func card(
    title: String = "Title",
    thread: String = "Thread",
    urgency: Components.Schemas.Urgency = .soon
) -> Components.Schemas.QuestionCard {
    .init(kind: .open, thread: .init(title: thread), title: title, summary: "s", to: "@x", urgency: urgency)
}

func question(
    _ id: String,
    from asker: String = "usr_a",
    to recipient: String = "usr_me",
    urgency: Components.Schemas.Urgency = .soon,
    state: Components.Schemas.QuestionState = .open,
    version: Int32 = 1,
    at minute: Double
) -> Question {
    let at = Date(timeIntervalSince1970: 1_800_000_000 + minute * 60)
    return Question(
        id: id,
        threadId: "thr_1",
        card: card(title: "Title \(id)", urgency: urgency),
        state: state,
        version: version,
        asker: person(asker),
        recipient: person(recipient),
        forwardedFrom: [],
        createdAt: at,
        updatedAt: at
    )
}

/// Waits briefly for work started on another task to reach the expected state.
func waitFor(_ condition: () -> Bool) async throws {
    for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
}

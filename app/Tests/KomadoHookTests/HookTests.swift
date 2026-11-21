// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import KomadoHook
import Testing

private func input(_ event: String, active: Bool? = nil) -> Data {
    var object: [String: Any] = ["session_id": "s1", "hook_event_name": event]
    if let active { object["stop_hook_active"] = active }
    return try! JSONSerialization.data(withJSONObject: object)
}

private func json(_ text: String?) throws -> [String: Any] {
    let text = try #require(text)
    return try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
}

@Test func stopsTheFinishOnceToHandOverAnAnswer() throws {
    let output = try json(Hook.run(input: input("Stop", active: false)) { session in
        #expect(session == "s1")
        return "<komado-message kind=\"answer\">…</komado-message>"
    })
    #expect(output["decision"] as? String == "block")
    #expect((output["reason"] as? String)?.hasPrefix("<komado-message") == true)
    #expect(Hook.run(input: input("Stop", active: true)) { _ in "answer" } == nil)
}

@Test func addsAnswersToTheNextPrompt() throws {
    let output = try json(Hook.run(input: input("UserPromptSubmit")) { _ in "answer" })
    let specific = try #require(output["hookSpecificOutput"] as? [String: Any])
    #expect(specific["hookEventName"] as? String == "UserPromptSubmit")
    #expect(specific["additionalContext"] as? String == "answer")
}

@Test func staysQuietWithNothingToDeliverOrNoApp() {
    #expect(Hook.run(input: input("Stop")) { _ in nil } == nil)
    #expect(Hook.run(input: input("Stop")) { _ in "" } == nil)
    #expect(Hook.run(input: input("Stop")) { _ in throw AppGone() } == nil)
    #expect(Hook.run(input: Data("not json".utf8)) { _ in "answer" } == nil)
}

private struct AppGone: Error {}

@Test func givesUpOnAStuckAppWithinASecond() throws {
    let url = URL(fileURLWithPath: "/tmp/komado-hook-\(UUID().uuidString.prefix(8)).sock")
    let listener = try StuckApp(url)
    defer { listener.stop() }
    let started = Date()
    #expect(throws: (any Error).self) {
        _ = try BridgeClient(socket: url, timeout: 0.3).call("undelivered")
    }
    #expect(Date().timeIntervalSince(started) < 1)
}

/// Accepts connections and never answers.
private final class StuckApp: @unchecked Sendable {
    let server: BridgeServer

    init(_ url: URL) throws {
        server = BridgeServer(socket: url, verifier: Trust()) { request in
            try? await Task.sleep(for: .seconds(5))
            return BridgeResponse(id: request.id, result: .null)
        }
        try server.start()
    }

    func stop() { server.stop() }

    struct Trust: BridgePeerVerifier {
        func allows(_ peer: BridgePeer) -> Bool { true }
    }
}

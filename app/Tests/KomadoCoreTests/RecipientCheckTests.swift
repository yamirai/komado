// SPDX-License-Identifier: Apache-2.0
import KomadoAPI
import KomadoCore
import Testing

private let people = ["tanaka", "tanabe", "sato", "al"].map(person)

@Test func sendsToANamedConnection() {
    #expect(RecipientCheck.resolve("@Tanaka", connections: people, suggestions: []) == .send(person("tanaka")))
}

@Test func asksBeforeUsingTheFirstSuggestion() {
    let outcome = RecipientCheck.resolve(nil, connections: people, suggestions: [person("sato")])
    #expect(outcome == .unnamed(suggestion: person("sato")))
    #expect(RecipientCheck.explanation(outcome)?.contains("Tell the engineer \"Asking @sato\"") == true)
    #expect(RecipientCheck.resolve("@", connections: people, suggestions: []) == .unnamed(suggestion: nil))
}

@Test func refusesOthersWithCloseConnectionsOnly() {
    guard case .unknown(let named, let close) = RecipientCheck.resolve("@tanaku", connections: people, suggestions: []) else {
        Issue.record("expected a refusal")
        return
    }
    #expect(named == "@tanaku")
    #expect(close.map(\.userId) == ["tanaka", "tanabe"])
    guard case .unknown(_, let short) = RecipientCheck.resolve("@bo", connections: people, suggestions: []) else { return }
    #expect(short.isEmpty)
}

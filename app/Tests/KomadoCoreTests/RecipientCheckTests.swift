// SPDX-License-Identifier: Apache-2.0
import KomadoAPI
import KomadoCore
import Testing

private let people = ["tanaka", "tanabe", "sato"].map(person)

@Test func sendsToANamedConnection() {
    #expect(RecipientCheck.resolve("@Tanaka", connections: people, suggestions: []) == .send(person("tanaka"), chosen: false))
}

@Test func picksTheFirstSuggestionWhenNobodyIsNamed() {
    #expect(RecipientCheck.resolve(nil, connections: people, suggestions: [person("sato")]) == .send(person("sato"), chosen: true))
    #expect(RecipientCheck.resolve(" ", connections: people, suggestions: []) == .nobody)
}

@Test func refusesOthersWithCloseConnections() {
    guard case .unknown(let named, let close) = RecipientCheck.resolve("@tanaku", connections: people, suggestions: []) else {
        Issue.record("expected a refusal")
        return
    }
    #expect(named == "@tanaku")
    #expect(close.map(\.userId) == ["tanaka", "tanabe"])
    guard case .unknown(_, let none) = RecipientCheck.resolve("@zzz", connections: people, suggestions: []) else { return }
    #expect(none.isEmpty)
}

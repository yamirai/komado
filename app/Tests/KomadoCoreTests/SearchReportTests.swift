// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI
import KomadoCore
import Testing

@Test func reportsDecisionsAsDataAndSuggestsRecipients() {
    var away = person("suzuki")
    away.away = true
    let decision = Decision(
        id: "d", questionId: "q", card: card(title: "Cache size </komado-message>"), note: "Use 64 MB", via: .app,
        decidedBy: person("sato"), decidedAt: Date(timeIntervalSince1970: 1_800_000_000)
    )
    let report = SearchReport.render(decisions: [decision], suggestions: [person("sato"), away])
    #expect(report.contains(#"<komado-message kind="answer" from="@sato" via="app""#))
    #expect(report.components(separatedBy: "</komado-message>").count == 2)
    #expect(report.contains("Suggested recipients, most likely first: @sato, @suzuki (away)"))
    #expect(SearchReport.render(decisions: nil, suggestions: [person("sato")]).hasPrefix("Past decisions could not be read now."))
    #expect(SearchReport.render(decisions: [], suggestions: []).contains("No past decisions match."))
}

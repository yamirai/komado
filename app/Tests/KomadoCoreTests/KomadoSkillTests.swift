// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

@Test func coversWhatSpecEightThreeAsksOfTheSkill() {
    let text = KomadoSkill.text
    #expect(text.hasPrefix("---\nname: komado\ndescription: "))
    for required in ["komado_search", "komado_ask", "2 to 4 options", "recommend", "evidence", "Never put secrets",
                     "Keep working", "<komado-message>", "Tell the engineer", "komado_reply"] {
        #expect(text.contains(required), "\(required)")
    }
}

@Test func writesTheSkillIntoAClaudeDirectory() throws {
    let claude = FileManager.default.temporaryDirectory.appending(path: "komado-skill-\(UUID().uuidString)")
    try KomadoSkill.write(into: claude)
    let written = try String(contentsOf: claude.appending(path: "skills/komado/SKILL.md"), encoding: .utf8)
    #expect(written == KomadoSkill.text)
}

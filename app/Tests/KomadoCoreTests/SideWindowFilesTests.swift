// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

@Test func sideWindowSettingsLeaveOnlyReadingAndAskBeforeAnswering() throws {
    let object = try JSONSerialization.jsonObject(with: Data(SideWindowFiles.settings.utf8)) as? [String: Any]
    let permissions = try #require(object?["permissions"] as? [String: [String]])
    #expect(permissions["ask"] == ["mcp__komado__komado_answer", "mcp__komado__komado_reply"])
    let deny = try #require(permissions["deny"])
    for denied in ["Bash", "Edit", "Write", "Read(./config.toml)", "Read(./cache.db*)", "Read(~/.ssh/**)", "mcp__komado__komado_ask"] {
        #expect(deny.contains(denied), "\(denied)")
    }
    #expect(permissions["allow"]?.contains("mcp__komado__komado_answer") == false)
    // Reading is allowed inside ~/.komado only.
    #expect(permissions["allow"]?.filter { $0.hasPrefix("Read") } == ["Read(./**)"])
}

@Test func loopPromptIsTheOneInTheSpec() {
    #expect(SideWindowFiles.loop.hasPrefix("Check unanswered questions addressed to you with komado_inbox."))
    #expect(SideWindowFiles.loop.hasSuffix("Send an answer with komado_answer only when the user asks you to."))
    #expect(SideWindowFiles.guidance.contains("Never answer on your own."))
}

@Test func writesMissingFilesAndKeepsTheUsersOwn() throws {
    let home = KomadoHome(root: FileManager.default.temporaryDirectory.appending(path: "komado-side-\(UUID().uuidString)"))
    try FileManager.default.createDirectory(at: home.root, withIntermediateDirectories: true)
    try Data("mine\n".utf8).write(to: home.root.appending(path: "CLAUDE.md"))
    try SideWindowFiles.write(into: home)
    #expect(try String(contentsOf: home.root.appending(path: "CLAUDE.md"), encoding: .utf8) == "mine\n")
    #expect(try String(contentsOf: home.root.appending(path: ".claude/loop.md"), encoding: .utf8) == SideWindowFiles.loop + "\n")
    #expect(try String(contentsOf: home.root.appending(path: ".claude/settings.json"), encoding: .utf8) == SideWindowFiles.settings)
}

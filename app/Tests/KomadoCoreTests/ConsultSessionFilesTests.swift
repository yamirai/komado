// SPDX-License-Identifier: Apache-2.0
import CryptoKit
import Foundation
import KomadoCore
import Testing

@Test func consultSessionSettingsLeaveOnlyReadingAndAskBeforeAnswering() throws {
    let object = try JSONSerialization.jsonObject(with: Data(ConsultSessionFiles.settings.utf8)) as? [String: Any]
    let permissions = try #require(object?["permissions"] as? [String: [String]])
    #expect(permissions["ask"] == [
        "mcp__komado__komado_answer", "mcp__komado__komado_reply",
        "mcp__plugin_komado_komado__komado_answer", "mcp__plugin_komado_komado__komado_reply",
    ])
    for denied in ["mcp__plugin_komado_komado__komado_ask", "mcp__plugin_komado_komado__komado_cancel"] {
        #expect(permissions["deny"]?.contains(denied) == true, "\(denied)")
    }
    let deny = try #require(permissions["deny"])
    for denied in ["Bash", "Edit", "Write", "Read(./config.toml)", "Read(./cache.db*)", "Read(~/.ssh/**)", "mcp__komado__komado_ask"] {
        #expect(deny.contains(denied), "\(denied)")
    }
    #expect(permissions["allow"]?.contains("mcp__komado__komado_answer") == false)
    // Reading is allowed inside ~/.komado only.
    #expect(permissions["allow"]?.filter { $0.hasPrefix("Read") } == ["Read(./**)"])
}

@Test func loopPromptIsTheOneInTheSpec() {
    #expect(ConsultSessionFiles.loop.hasPrefix("Check unanswered questions addressed to you with komado_inbox."))
    #expect(ConsultSessionFiles.loop.hasSuffix("Send an answer with komado_answer only when the user asks you to."))
    #expect(ConsultSessionFiles.guidance.contains("Never answer on your own."))
}

@Test func writesMissingFilesAndKeepsTheUsersOwn() throws {
    let home = KomadoHome(root: FileManager.default.temporaryDirectory.appending(path: "komado-side-\(UUID().uuidString)"))
    let defaults = try #require(UserDefaults(suiteName: "komado-side-\(UUID().uuidString)"))
    try FileManager.default.createDirectory(at: home.root, withIntermediateDirectories: true)
    try Data("mine\n".utf8).write(to: home.root.appending(path: "CLAUDE.md"))
    let updates = try ConsultSessionFiles.write(into: home, defaults: defaults)
    #expect(updates.map(\.path) == ["CLAUDE.md"])
    // Keeping theirs is remembered until komado's version changes again.
    try ConsultSessionFiles.resolve(updates[0], accept: false, in: home, defaults: defaults)
    #expect(try ConsultSessionFiles.write(into: home, defaults: defaults).isEmpty)
    #expect(try String(contentsOf: home.root.appending(path: "CLAUDE.md"), encoding: .utf8) == "mine\n")
    #expect(try String(contentsOf: home.root.appending(path: ".claude/loop.md"), encoding: .utf8) == ConsultSessionFiles.loop + "\n")
    #expect(try String(contentsOf: home.root.appending(path: ".claude/settings.json"), encoding: .utf8) == ConsultSessionFiles.settings)
}

@Test func replacesFilesStillAsKomadoWroteThemAndShowsEditsAsADifference() throws {
    let home = KomadoHome(root: FileManager.default.temporaryDirectory.appending(path: "komado-side-\(UUID().uuidString)"))
    let defaults = try #require(UserDefaults(suiteName: "komado-side-\(UUID().uuidString)"))
    try ConsultSessionFiles.write(into: home, defaults: defaults)
    let loop = home.root.appending(path: ".claude/loop.md")
    // An earlier komado wrote another default, untouched by the user.
    try Data("old default\n".utf8).write(to: loop)
    let hash = SHA256.hash(data: Data("old default\n".utf8)).map { String(format: "%02x", $0) }.joined()
    defaults.set([".claude/loop.md": hash], forKey: "sideWindowFilesWritten")
    #expect(try ConsultSessionFiles.write(into: home, defaults: defaults).isEmpty)
    #expect(try String(contentsOf: loop, encoding: .utf8) == ConsultSessionFiles.loop + "\n")
    // An edit by the user is kept and offered as a difference.
    try Data("Check unanswered questions addressed to you with komado_inbox.\nMy line.\n".utf8).write(to: loop)
    let update = try #require(try ConsultSessionFiles.write(into: home, defaults: defaults).first)
    #expect(update.difference.contains("- My line."))
    #expect(update.difference.contains("+ If there are none, say nothing."))
    try ConsultSessionFiles.resolve(update, accept: true, in: home, defaults: defaults)
    #expect(try String(contentsOf: loop, encoding: .utf8) == ConsultSessionFiles.loop + "\n")
}

@Test func rendersALineDifference() {
    #expect(LineDifference.render(from: "a\nb\nc", to: "a\nx\nc") == "  a\n- b\n+ x\n  c")
    #expect(LineDifference.render(from: "1\n2\n3\n4\n5\n6", to: "1\n2\n3\n4\n5\n7") == "…\n  4\n  5\n- 6\n+ 7")
}

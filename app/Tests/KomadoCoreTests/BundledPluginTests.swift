// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing

/// The Claude Code plugin the app carries in Contents/Resources/ClaudePlugins (spec 8.3, D-092).
private let marketplace = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "resources/ClaudePlugins")
private let plugin = marketplace.appending(path: "plugins/komado")

private func json(_ path: String, in folder: URL = plugin) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: Data(contentsOf: folder.appending(path: path))) as? [String: Any])
}

@Test func listsTheOnePluginInItsMarketplace() throws {
    let manifest = try json(".claude-plugin/marketplace.json", in: marketplace)
    #expect(manifest["name"] as? String == "komado")
    let plugins = try #require(manifest["plugins"] as? [[String: Any]])
    #expect(plugins.map { $0["name"] as? String } == ["komado"])
    #expect(plugins.first?["source"] as? String == "./plugins/komado")
    #expect(try json(".claude-plugin/plugin.json")["name"] as? String == "komado")
}

@Test func runsTheExecutablesInsideTheApp() throws {
    // Claude Code reads the plugin in place, so the plugin root is
    // Komado.app/Contents/Resources/ClaudePlugins/plugins/komado.
    let tools = "${CLAUDE_PLUGIN_ROOT}/../../../../MacOS/"
    let servers = try #require(try json(".mcp.json")["mcpServers"] as? [String: [String: Any]])
    #expect(servers["komado"]?["command"] as? String == tools + "komado-mcp")
    let hooks = try #require(try json("hooks/hooks.json")["hooks"] as? [String: [[String: Any]]])
    #expect(hooks.keys.sorted() == ["Stop", "UserPromptSubmit"])
    for entries in hooks.values {
        let commands = entries.flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }.map { $0["command"] as? String }
        #expect(commands == ["\"\(tools)komado-hook\""])
    }
}

@Test func coversWhatSpecEightThreeAsksOfTheSkill() throws {
    let text = try String(contentsOf: plugin.appending(path: "skills/komado/SKILL.md"), encoding: .utf8)
    #expect(text.hasPrefix("---\nname: komado\ndescription: "))
    for required in ["komado_search", "komado_ask", "2 to 4 options", "recommend", "evidence", "Never put secrets",
                     "Keep working", "<komado-message>", "Tell the engineer", "komado_reply"] {
        #expect(text.contains(required), "\(required)")
    }
}

// The skill's HTML guide and templates ship with it, and the templates stay self-contained (D-137).
@Test func carriesTheOnePagerHTMLGuideAndTemplates() throws {
    let skill = plugin.appending(path: "skills/komado")
    #expect(try String(contentsOf: skill.appending(path: "SKILL.md"), encoding: .utf8).contains("html.md"))
    let guide = try String(contentsOf: skill.appending(path: "html.md"), encoding: .utf8)
    for required in ["templates/explainer.html", "templates/sample.html", "examples/explainer.html",
                     "Say first what you need decided", "Start from the premises", "Show it rather than tell it",
                     "Keep the words few", "Embed every image in the file as a `data:` URI"] {
        #expect(guide.contains(required), "\(required)")
    }
    for name in ["templates/explainer", "templates/sample", "examples/explainer", "examples/sample-a", "examples/sample-b"] {
        let page = try String(contentsOf: skill.appending(path: "\(name).html"), encoding: .utf8)
        #expect(page.contains("color-scheme: light dark"), "\(name)")
        for outside in ["<script", "<link", "@import", "src=\"http", "url(http"] {
            #expect(!page.contains(outside), "\(name): \(outside)")
        }
    }
}

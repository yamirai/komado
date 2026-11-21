// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

@Test func startsTheSideWindowInKomadoHomeWithOnlyKomadosServer() throws {
    let home = KomadoHome(root: FileManager.default.temporaryDirectory.appending(path: "komado-launch-\(UUID().uuidString)"))
    let launcher = SideWindowLauncher(home: home, mcpPath: "/Applications/Komado.app/Contents/MacOS/komado-mcp")
    var ran: (arguments: [String], directory: URL)?
    let output = try launcher.open { arguments, directory in
        ran = (arguments, directory)
        return (0, "bg_123")
    }
    #expect(output == "bg_123")
    #expect(ran?.directory == home.root)
    let arguments = try #require(ran?.arguments)
    #expect(Array(arguments.prefix(4)) == ["--bg", "--name", "komado", "--strict-mcp-config"])
    let config = try JSONSerialization.jsonObject(with: Data(arguments[5].utf8)) as? [String: [String: [String: String]]]
    #expect(config?["mcpServers"]?["komado"]?["command"] == "/Applications/Komado.app/Contents/MacOS/komado-mcp")
    // /loop is left for the user to type.
    #expect(!arguments.contains { $0.contains("/loop") })
    #expect(FileManager.default.fileExists(atPath: home.root.appending(path: ".claude/settings.json").path))
    #expect(throws: ClaudeIntegration.Failure.self) { try launcher.open { _, _ in (1, "no") } }
    var resumed: [String] = []
    _ = try launcher.open(resuming: true) { arguments, _ in
        resumed = arguments
        return (0, "")
    }
    #expect(Array(resumed.prefix(3)) == ["--bg", "--resume", "komado"])
}

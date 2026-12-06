// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

@Test func startsTheConsultSessionInKomadoHomeWithOnlyKomadosServer() throws {
    let home = KomadoHome(root: FileManager.default.temporaryDirectory.appending(path: "komado-launch-\(UUID().uuidString)"))
    let launcher = ConsultSessionLauncher(home: home, mcpPath: "/Applications/Komado.app/Contents/MacOS/komado-mcp")
    let defaults = try #require(UserDefaults(suiteName: "komado-launch-\(UUID().uuidString)"))
    var ran: (arguments: [String], directory: URL)?
    let updates = try launcher.open(defaults: defaults) { arguments, directory in
        ran = (arguments, directory)
        return (0, "bg_123")
    }
    #expect(updates.isEmpty)
    #expect(ran?.directory == home.root)
    let arguments = try #require(ran?.arguments)
    #expect(Array(arguments.prefix(4)) == ["--bg", "--name", "komado", "--strict-mcp-config"])
    let config = try JSONSerialization.jsonObject(with: Data(arguments[5].utf8)) as? [String: [String: [String: String]]]
    #expect(config?["mcpServers"]?["komado"]?["command"] == "/Applications/Komado.app/Contents/MacOS/komado-mcp")
    // The fixed /loop 10m is the startup prompt and the only text passed (D-086).
    #expect(Array(arguments.suffix(2)) == ["--", "/loop 10m"])
    #expect(arguments.filter { $0.contains("/loop") } == ["/loop 10m"])
    #expect(FileManager.default.fileExists(atPath: home.root.appending(path: ".claude/settings.json").path))
    #expect(throws: ClaudeIntegration.Failure.self) { try launcher.open(defaults: defaults) { _, _ in (1, "no") } }
    var resumed: [String] = []
    try launcher.open(resuming: true, defaults: defaults) { arguments, _ in
        resumed = arguments
        return (0, "")
    }
    #expect(Array(resumed.prefix(3)) == ["--bg", "--resume", "komado"])
    #expect(Array(resumed.suffix(2)) == ["--", "/loop 10m"])
}

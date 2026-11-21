// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

/// A temporary stand-in for ~/.komado; tests never touch the real one.
private func temporaryHome() throws -> KomadoHome {
    let root = FileManager.default.temporaryDirectory.appending(path: "komado-home-\(UUID().uuidString)")
    return KomadoHome(root: root)
}

@Test func createsAPrivateHomeWithADefaultConfig() throws {
    let home = try temporaryHome()
    defer { try? FileManager.default.removeItem(at: home.root) }
    try home.prepare()

    for directory in [home.root, home.runDirectory] {
        let attributes = try FileManager.default.attributesOfItem(atPath: directory.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o700)
    }
    #expect(try home.loadConfig() == KomadoConfig())
}

@Test func neverOverwritesTheUsersConfig() throws {
    let home = try temporaryHome()
    defer { try? FileManager.default.removeItem(at: home.root) }
    try FileManager.default.createDirectory(at: home.root, withIntermediateDirectories: true)
    let edited = "server = \"https://komado.example.com\"\n"
    try Data(edited.utf8).write(to: home.configFile)

    try home.prepare()
    #expect(try String(contentsOf: home.configFile, encoding: .utf8) == edited)
    #expect(try home.loadConfig().server == URL(string: "https://komado.example.com")!)
}

@Test func readsTheHTMLNetworkSetting() throws {
    let allow = try KomadoConfig.parse("""
        [html]
        network = "allowlist"
        allowlist = ["cdn.example.com", "fonts.example.com"]
        """)
    #expect(allow.htmlNetwork == .allowlist(["cdn.example.com", "fonts.example.com"]))
    #expect(try KomadoConfig.parse("[html]\nnetwork = \"none\"").htmlNetwork == .none)
    #expect(throws: KomadoConfig.Failure.unknownHTMLNetwork("some")) {
        try KomadoConfig.parse("[html]\nnetwork = \"some\"")
    }
}

@Test func connectsOnlyOverHTTPS() {
    #expect(throws: KomadoConfig.Failure.serverNotHTTPS("http://komado.example.com")) {
        try KomadoConfig.parse("server = \"http://komado.example.com\"")
    }
    #expect(throws: KomadoConfig.Failure.self) { try KomadoConfig.parse("server = [") }
}

@Test func tellsTheSampleServerApart() {
    #expect(KomadoConfig.isSampleServer(URL(string: "https://app.komado.dev")!))
    #expect(KomadoConfig.isSampleServer(URL(string: "https://APP.KOMADO.dev/")!))
    #expect(!KomadoConfig.isSampleServer(URL(string: "https://komado.example.com")!))
    #expect(!KomadoConfig.isSampleServer(URL(string: "https://app.komado.dev:8443")!))
    // The site is not the API server (D-085).
    #expect(!KomadoConfig.isSampleServer(URL(string: "https://komado.dev")!))
}

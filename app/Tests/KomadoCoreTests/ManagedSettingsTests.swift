// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

@Test func theOrganizationsServerAndTheStricterHTMLRuleApply() {
    let user = KomadoConfig(server: KomadoConfig.defaultServer, htmlNetwork: .allowlist(["a.example", "b.example"]))
    let managed = ManagedSettings(server: URL(string: "https://komado.example.com")!, htmlNetwork: .allowlist(["b.example", "c.example"]))
    let config = managed.applied(to: user)
    #expect(config.server.absoluteString == "https://komado.example.com")
    #expect(config.htmlNetwork == .allowlist(["b.example"]))
    #expect(ManagedSettings(htmlNetwork: .any).applied(to: user).htmlNetwork == user.htmlNetwork)
    #expect(ManagedSettings(htmlNetwork: HTMLNetwork.none).applied(to: user).htmlNetwork == HTMLNetwork.none)
    #expect(ManagedSettings(htmlNetwork: .allowlist(["x.example"])).applied(to: KomadoConfig()).htmlNetwork == .allowlist(["x.example"]))
    #expect(ManagedSettings().applied(to: user) == user)
}

@Test func ignoresValuesNotSetByAProfile() throws {
    // Values a user wrote with `defaults write` are not forced, so they are not the organization's.
    let defaults = try #require(UserDefaults(suiteName: "komado-managed-\(UUID().uuidString)"))
    defaults.set("https://komado.example.com", forKey: "Server")
    defaults.set("none", forKey: "HTMLNetwork")
    #expect(ManagedSettings.read(defaults) == ManagedSettings())
}

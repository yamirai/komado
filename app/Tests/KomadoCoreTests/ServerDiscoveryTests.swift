// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

private let server = URL(string: "https://komado.example.com")!

private func responses(_ bodies: [String: String]) -> @Sendable (URL) async throws -> Data {
    { url in
        guard let body = bodies[url.absoluteString] else { throw URLError(.cannotFindHost) }
        return Data(body.utf8)
    }
}

@Test func discoversACustomServersSignIn() async throws {
    let load = responses([
        "https://komado.example.com/.well-known/komado": #"{"apiVersions":["v2","v1"],"oidc":{"issuer":"https://id.example.com","clientId":"komado-app"}}"#,
        "https://id.example.com/.well-known/openid-configuration": #"{"issuer":"https://id.example.com","authorization_endpoint":"https://id.example.com/auth","token_endpoint":"https://id.example.com/token"}"#,
    ])
    let discovery = try await ServerDiscovery.fetch(server: server, load: load)
    #expect(discovery.clientID == "komado-app")
    let configuration = try await discovery.signInConfiguration(load: load)
    #expect(configuration.authorizationEndpoint.absoluteString == "https://id.example.com/auth")
    #expect(configuration.redirectURI.absoluteString == "dev.komado.app:/oauth2redirect")
    // The email lets the server restrict sign-in to its domains (D-080).
    #expect(configuration.scope == "openid email")
}

@Test func refusesWhatIsNotAKomadoServerThisAppCanUse() async {
    await #expect(throws: ServerDiscovery.Failure.notHTTPS) {
        _ = try await ServerDiscovery.fetch(server: URL(string: "http://komado.example.com")!, load: responses([:]))
    }
    await #expect(throws: ServerDiscovery.Failure.unreachable) { _ = try await ServerDiscovery.fetch(server: server, load: responses([:])) }
    await #expect(throws: ServerDiscovery.Failure.notKomado) {
        _ = try await ServerDiscovery.fetch(server: server, load: responses(["https://komado.example.com/.well-known/komado": "<html>"]))
    }
    await #expect(throws: ServerDiscovery.Failure.unsupportedVersion) {
        _ = try await ServerDiscovery.fetch(
            server: server,
            load: responses(["https://komado.example.com/.well-known/komado": #"{"apiVersions":["v3"],"oidc":{"issuer":"https://id.example.com","clientId":"c"}}"#])
        )
    }
}

@Test func setsTheServerAndKeepsTheRestOfTheConfig() throws {
    let config = "# komado\nserver = \"https://app.komado.dev\"\n\n[html]\nnetwork = \"none\"\n"
    let updated = KomadoConfig.settingServer(server, in: config)
    #expect(updated == "# komado\nserver = \"https://komado.example.com\"\n\n[html]\nnetwork = \"none\"\n")
    #expect(try KomadoConfig.parse(updated).server == server)
    #expect(KomadoConfig.settingServer(server, in: "[html]\nnetwork = \"any\"\n") == "server = \"https://komado.example.com\"\n[html]\nnetwork = \"any\"\n")
    #expect(try KomadoConfig.parse(KomadoConfig.settingServer(server, in: "")).server == server)
}

@Test func refusesAProviderDocumentForAnotherIssuer() async throws {
    let load = responses([
        "https://komado.example.com/.well-known/komado": #"{"apiVersions":["v1"],"oidc":{"issuer":"https://id.example.com","clientId":"c"}}"#,
        "https://id.example.com/.well-known/openid-configuration": #"{"issuer":"https://evil.example.net","authorization_endpoint":"https://evil.example.net/auth","token_endpoint":"https://evil.example.net/token"}"#,
    ])
    let discovery = try await ServerDiscovery.fetch(server: server, load: load)
    await #expect(throws: ServerDiscovery.Failure.noProvider) { _ = try await discovery.signInConfiguration(load: load) }
}

@Test func keepsArrayLinesAndLineEndingsWhenSettingTheServer() {
    let arrays = "matrix = [\n[1, 2],\n[3, 4]\n]\n[html]\nnetwork = \"any\"\n"
    #expect(KomadoConfig.settingServer(server, in: arrays) == "matrix = [\n[1, 2],\n[3, 4]\n]\nserver = \"https://komado.example.com\"\n[html]\nnetwork = \"any\"\n")
    #expect(KomadoConfig.settingServer(server, in: "server = \"x\"\r\n") == "server = \"https://komado.example.com\"\r\n")
}

@Test func leavesAnUnreadableConfigAsItIs() throws {
    let home = KomadoHome(root: FileManager.default.temporaryDirectory.appending(path: "komado-config-\(UUID().uuidString)"))
    try home.prepare()
    try Data([0xFF, 0xFE]).write(to: home.configFile)
    #expect(throws: KomadoConfig.Failure.self) { try home.setServer(server) }
    #expect(try Data(contentsOf: home.configFile) == Data([0xFF, 0xFE]))
}

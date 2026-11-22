// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing
import WebKit

@Test func writesACSPForEachSetting() {
    #expect(HTMLNetworkRules.contentSecurityPolicy(.any) == "default-src * 'unsafe-inline' 'unsafe-eval' data: blob:")
    #expect(
        HTMLNetworkRules.contentSecurityPolicy(.none)
            == "default-src 'unsafe-inline' 'unsafe-eval' data: blob:; form-action 'none'"
    )
    #expect(
        HTMLNetworkRules.contentSecurityPolicy(.allowlist(["cdn.example.com"]))
            == "default-src 'unsafe-inline' 'unsafe-eval' data: blob: https://cdn.example.com wss://cdn.example.com; form-action 'none'"
    )
}

private func rules(_ network: HTMLNetwork) throws -> [[String: [String: String]]] {
    let json = try #require(HTMLNetworkRules.contentRules(network))
    return try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: [String: String]]])
}

@Test func blocksTheWebInContentRulesUnlessAllowed() throws {
    #expect(HTMLNetworkRules.contentRules(.any) == nil)
    #expect(try rules(.none).map { $0["action"]?["type"] } == ["block", "block"])

    let allow = try rules(.allowlist(["cdn.example.com"]))
    #expect(allow.map { $0["action"]?["type"] } == ["block", "block", "ignore-previous-rules", "ignore-previous-rules"])
    let filter = try #require(allow[2]["trigger"]?["url-filter"])
    #expect(filter == #"^https?://cdn\.example\.com(:[0-9]+)?/"#)
    let matches = { (url: String) in url.firstMatch(of: try! Regex(filter)) != nil }
    #expect(matches("https://cdn.example.com/lib.js"))
    #expect(matches("https://cdn.example.com:8443/lib.js"))
    #expect(!matches("https://cdn.example.com:80@evil.example/"))
    #expect(!matches("https://cdn.example.com.evil.example/"))
}

@Test func acceptsOnlyPlainDomainsInTheAllowlist() throws {
    #expect(HTMLNetworkRules.isValidDomain("cdn.example.com"))
    #expect(HTMLNetworkRules.isValidDomain("a-b.example.co.jp"))
    for invalid in ["example", "*.example.com", "https://example.com", "example.com; script-src *", "Example.com", "-a.example.com"] {
        #expect(!HTMLNetworkRules.isValidDomain(invalid), "\(invalid)")
    }
    #expect(try KomadoConfig.parse("[html]\nnetwork = \"allowlist\"\nallowlist = [\"CDN.Example.com\"]").htmlNetwork == .allowlist(["cdn.example.com"]))
    #expect(throws: KomadoConfig.Failure.invalidAllowlistDomain("example.com; script-src *")) {
        try KomadoConfig.parse("[html]\nnetwork = \"allowlist\"\nallowlist = [\"example.com; script-src *\"]")
    }
}

@MainActor
@Test func webKitCompilesTheRules() async throws {
    for network in [HTMLNetwork.none, .allowlist(["cdn.example.com", "fonts.example.com"])] {
        let rules = try #require(HTMLNetworkRules.contentRules(network))
        let store = try #require(WKContentRuleListStore(url: FileManager.default.temporaryDirectory.appending(path: "komado-rules-\(UUID().uuidString)")))
        let list = try await store.compileContentRuleList(forIdentifier: "test", encodedContentRuleList: rules)
        #expect(list != nil)
    }
}

@Test func takesWebRTCAwayUnlessTheNetworkIsOpen() throws {
    #expect(HTMLNetworkRules.blockingScript(.any) == nil)
    for network in [HTMLNetwork.none, .allowlist(["cdn.example.com"])] {
        let script = try #require(HTMLNetworkRules.blockingScript(network))
        #expect(script.contains("\"RTCPeerConnection\""))
        #expect(script.contains("\"webkitRTCPeerConnection\""))
        #expect(script.contains("configurable: false"))
    }
}

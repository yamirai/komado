// SPDX-License-Identifier: Apache-2.0
import CryptoKit
import Foundation
import KomadoAPI
import KomadoCore
import Testing

@Test func opensOnlyWebLinksAndShowsTheirHost() throws {
    func link(_ url: String) -> Components.Schemas.AttachedLink { .init(url: url, kind: .init(.doc), title: "Design doc") }
    let destination = try #require(LinkDestination(link("https://docs.example.com/design?x=1")))
    #expect(destination.host == "docs.example.com")
    #expect(LinkDestination(link("file:///etc/hosts")) == nil)
    #expect(LinkDestination(link("javascript:alert(1)")) == nil)
    #expect(LinkDestination(link("komado://invite?token=x")) == nil)
}

private let content = Data("<p>hello</p>".utf8)
private let contentHash = SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined()

private func htmlAsset(sha256: String = contentHash, size: Int32 = Int32(content.count)) -> Components.Schemas.AssetRef {
    .init(value2: .init(id: "ast_1", kind: .html, mediaType: .textHtml, size: size, sha256: sha256))
}

@Test func keepsAnAssetOnlyWhenItMatchesTheCard() async throws {
    let transport = MockTransport { _, _ in
        (200, #"{"asset":{"id":"ast_1","kind":"html","mediaType":"text/html","size":12,"sha256":"x"},"downloadUrl":"https://komado.example.com/v1/assets/ast_1/content?expires=1&sig=s","expiresAt":"2026-11-21T00:15:00Z"}"#)
    }
    let downloads = Locked(0)
    let loader = AssetLoader(client: signedInSession(transport).client) { _ in
        downloads.withLock { $0 += 1 }
        return content
    }
    #expect(try await loader.data(for: htmlAsset()) == content)
    #expect(try await loader.data(for: htmlAsset()) == content)
    #expect(downloads.value == 1)

    let tampered = AssetLoader(client: signedInSession(transport).client) { _ in Data("<p>other</p>".utf8) }
    await #expect(throws: AssetLoader.Failure.mismatch) { _ = try await tampered.data(for: htmlAsset()) }
}

@Test func fetchesOverHTTPSOrFromThisMacOnly() async throws {
    let plain = MockTransport { _, _ in
        (200, #"{"asset":{"id":"ast_1","kind":"html","mediaType":"text/html","size":12,"sha256":"x"},"downloadUrl":"http://komado.example.com/c","expiresAt":"2026-11-21T00:15:00Z"}"#)
    }
    let loader = AssetLoader(client: signedInSession(plain).client) { _ in content }
    await #expect(throws: AssetLoader.Failure.unavailable) { _ = try await loader.data(for: htmlAsset()) }
    let local = MockTransport { _, _ in
        (200, #"{"asset":{"id":"ast_1","kind":"html","mediaType":"text/html","size":12,"sha256":"x"},"downloadUrl":"http://localhost:8787/c","expiresAt":"2026-11-21T00:15:00Z"}"#)
    }
    #expect(try await AssetLoader(client: signedInSession(local).client) { _ in content }.data(for: htmlAsset()) == content)
}

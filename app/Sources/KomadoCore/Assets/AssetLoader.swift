// SPDX-License-Identifier: Apache-2.0
import CryptoKit
import Foundation
import KomadoAPI

extension Components.Schemas.AssetRef {
    /// The fields both kinds share: the asset's ID, its size and the hash of its content.
    public var common: (id: String, size: Int, sha256: String)? {
        if let image = value1 { return (image.id, Int(image.size), image.sha256) }
        if let html = value2 { return (html.id, Int(html.size), html.sha256) }
        return nil
    }
}

/// Fetches an image or HTML attached to a question through the short-lived signed URL the server
/// issues to its parties (spec 6.5), and keeps it only if it matches the card's size and hash.
public actor AssetLoader {
    public enum Failure: Error, Equatable {
        case unavailable
        case mismatch
    }

    let client: Client
    let download: @Sendable (URL) async throws -> Data
    private var loaded: [String: Data] = [:]

    public init(
        client: Client,
        download: @escaping @Sendable (URL) async throws -> Data = { try await URLSession.shared.data(from: $0).0 }
    ) {
        self.client = client
        self.download = download
    }

    public func data(for asset: Components.Schemas.AssetRef) async throws -> Data {
        guard let asset = asset.common else { throw Failure.unavailable }
        if let data = loaded[asset.id] { return data }
        guard case .ok(let ok) = try await client.assetsGet(path: .init(id: asset.id)),
            let url = URL(string: try ok.body.json.downloadUrl)
        else { throw Failure.unavailable }
        let data = try await download(url)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        // The card names the content; anything else is not shown.
        guard data.count == asset.size, hash == asset.sha256.lowercased() else { throw Failure.mismatch }
        loaded[asset.id] = data
        return data
    }
}

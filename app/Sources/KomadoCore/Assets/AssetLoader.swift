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

    private let client: Client
    private let download: @Sendable (URL) async throws -> Data
    /// Recently viewed assets, dropped under memory pressure or past the cost limit.
    private let loaded = NSCache<NSString, NSData>()
    /// Fetches under way, so two views showing the same asset download it once.
    private var fetching: [String: Task<Data, any Error>] = [:]

    public init(
        client: Client,
        download: @escaping @Sendable (URL) async throws -> Data = AssetLoader.fetch
    ) {
        self.client = client
        self.download = download
        loaded.totalCostLimit = 64 << 20
    }

    public func data(for asset: Components.Schemas.AssetRef) async throws -> Data {
        guard let asset = asset.common else { throw Failure.unavailable }
        if let data = loaded.object(forKey: asset.id as NSString) { return data as Data }
        if let fetch = fetching[asset.id] { return try await fetch.value }
        let fetch = Task { try await verifiedContent(of: asset) }
        fetching[asset.id] = fetch
        defer { fetching[asset.id] = nil }
        let data = try await fetch.value
        loaded.setObject(data as NSData, forKey: asset.id as NSString, cost: data.count)
        return data
    }

    private func verifiedContent(of asset: (id: String, size: Int, sha256: String)) async throws -> Data {
        guard case .ok(let ok) = try await client.assetsGet(path: .init(id: asset.id)),
            let url = URL(string: try ok.body.json.downloadUrl), url.scheme?.lowercased() == "https"
        else { throw Failure.unavailable }
        let data = try await download(url)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        // The card names the content; anything else is not shown.
        guard data.count == asset.size, hash == asset.sha256.lowercased() else { throw Failure.mismatch }
        return data
    }

    /// A download that succeeded; an error page is unavailable rather than mismatched content.
    @Sendable
    public static func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw Failure.unavailable
        }
        return data
    }
}

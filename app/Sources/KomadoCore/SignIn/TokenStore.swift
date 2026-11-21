// SPDX-License-Identifier: Apache-2.0
import Foundation
import Security

/// komado's own tokens for one server (spec 6.2: kept in the Keychain).
public struct StoredTokens: Codable, Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    public var accessExpiresAt: Date

    public init(accessToken: String, refreshToken: String, accessExpiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.accessExpiresAt = accessExpiresAt
    }
}

public protocol TokenStore: Sendable {
    func load() throws -> StoredTokens?
    func save(_ tokens: StoredTokens) throws
    func clear() throws
}

/// Tokens in the login Keychain, one item per server.
public struct KeychainTokenStore: TokenStore {
    let item: KeychainItem

    public init(server: URL) {
        item = KeychainItem(service: "dev.komado.app.tokens", account: server.absoluteString)
    }

    public func load() throws -> StoredTokens? {
        try item.read().map { try JSONDecoder().decode(StoredTokens.self, from: $0) }
    }

    public func save(_ tokens: StoredTokens) throws {
        try item.write(JSONEncoder().encode(tokens))
    }

    public func clear() throws {
        try item.delete()
    }
}

/// Tokens in memory; for tests and previews.
public final class MemoryTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: StoredTokens?

    public init(_ tokens: StoredTokens? = nil) {
        self.tokens = tokens
    }

    public func load() throws -> StoredTokens? { lock.withLock { tokens } }
    public func save(_ tokens: StoredTokens) throws { lock.withLock { self.tokens = tokens } }
    public func clear() throws { lock.withLock { tokens = nil } }
}

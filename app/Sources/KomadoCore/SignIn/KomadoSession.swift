// SPDX-License-Identifier: Apache-2.0
import Foundation
import HTTPTypes
import KomadoAPI
import OpenAPIRuntime

/// Signing in to a komado server and calling it with komado's own tokens (spec 6.2, D-058).
public actor KomadoSession {
    public enum Failure: Error, Equatable {
        /// No tokens, or the server refused them: the user signs in again.
        case signedOut
        case rejected
    }

    let serverURL: URL
    let transport: any ClientTransport
    let store: any TokenStore
    let now: @Sendable () -> Date
    /// Refreshes a little before expiry, so a request in flight does not carry an expired token.
    let refreshMargin: TimeInterval = 60
    /// The tokens as last read from or written to the store; the Keychain is read once.
    private var cached: StoredTokens??
    /// The refresh under way; a refresh token works only once, so concurrent requests share it.
    private var refreshing: Task<StoredTokens, any Error>?

    public init(
        serverURL: URL,
        transport: any ClientTransport,
        store: any TokenStore,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.serverURL = serverURL
        self.transport = transport
        self.store = store
        self.now = now
    }

    /// A client whose requests carry a valid access token.
    public nonisolated var client: Client {
        Client(serverURL: serverURL, configuration: .komado, transport: transport, middlewares: [Authorization(session: self)])
    }

    public var isSignedIn: Bool {
        ((try? tokens()) ?? nil) != nil
    }

    /// Trades the provider's ID token for komado tokens and keeps them.
    public func signIn(idToken: String) async throws {
        _ = try await exchange(.init(value1: .init(idToken: idToken)))
    }

    /// Forgets the tokens, for when the server no longer accepts them.
    public func signOut() throws {
        try store.clear()
        cached = .some(nil)
    }

    /// Signs the user out and asks the server to end the sign-in, so a copy of the refresh token
    /// stops working too (D-106). The tokens are forgotten first and even when the server cannot be
    /// reached, so no request starts with them meanwhile.
    public func revokeAndSignOut() async {
        let refreshToken = ((try? tokens()) ?? nil)?.refreshToken
        try? signOut()
        guard let refreshToken else { return }
        _ = try? await Client(serverURL: serverURL, configuration: .komado, transport: transport)
            .v1RevokeToken(body: .json(.init(refreshToken: refreshToken)))
    }

    private func tokens() throws -> StoredTokens? {
        if let cached { return cached }
        let loaded = try store.load()
        cached = .some(loaded)
        return loaded
    }

    /// The access token to send, refreshed first when it is about to expire.
    func accessToken() async throws -> String {
        guard let tokens = try tokens() else { throw Failure.signedOut }
        if tokens.accessExpiresAt.timeIntervalSince(now()) > refreshMargin { return tokens.accessToken }
        if let refreshing { return try await refreshing.value.accessToken }
        let refresh = Task { try await exchange(.init(value2: .init(refreshToken: tokens.refreshToken))) }
        refreshing = refresh
        defer { refreshing = nil }
        do {
            return try await refresh.value.accessToken
        } catch Failure.signedOut {
            // The refresh token expired or was used elsewhere.
            try signOut()
            throw Failure.signedOut
        }
    }

    private func exchange(_ body: Components.Schemas.TokenRequest) async throws -> StoredTokens {
        switch try await Client(serverURL: serverURL, configuration: .komado, transport: transport).v1ExchangeToken(body: .json(body)) {
        case .ok(let ok):
            let response = try ok.body.json
            let tokens = StoredTokens(
                accessToken: response.accessToken,
                refreshToken: response.refreshToken,
                accessExpiresAt: now().addingTimeInterval(TimeInterval(response.expiresIn))
            )
            try store.save(tokens)
            cached = .some(tokens)
            return tokens
        case .unauthorized:
            throw Failure.signedOut
        default:
            throw Failure.rejected
        }
    }

    struct Authorization: ClientMiddleware {
        let session: KomadoSession

        func intercept(
            _ request: HTTPRequest,
            body: HTTPBody?,
            baseURL: URL,
            operationID: String,
            next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
        ) async throws -> (HTTPResponse, HTTPBody?) {
            var request = request
            request.headerFields[.authorization] = "Bearer \(try await session.accessToken())"
            return try await next(request, body, baseURL)
        }
    }
}

extension KomadoSession {
    /// Whether an error from a call means the user has to sign in again; the generated client wraps
    /// errors from the authorization middleware in a ClientError.
    public static func requiresSignIn(_ error: any Error) -> Bool {
        if case Failure.signedOut = error { return true }
        if let client = error as? ClientError { return requiresSignIn(client.underlyingError) }
        return false
    }
}

// SPDX-License-Identifier: Apache-2.0
import Foundation
import HTTPTypes
import KomadoAPI
import OpenAPIRuntime

/// Signing in to a komado server and calling it with komado's own tokens (spec 6.2, D-058).
public actor KomadoSession {
    public enum Failure: Error, Equatable {
        case signedOut
        case rejected(status: Int, code: String?)
    }

    let serverURL: URL
    let transport: any ClientTransport
    let store: any TokenStore
    let now: @Sendable () -> Date
    /// Refreshes a little before expiry, so a request in flight does not carry an expired token.
    let refreshMargin: TimeInterval = 60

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

    private var anonymousClient: Client {
        Client(serverURL: serverURL, transport: transport)
    }

    /// A client whose requests carry a valid access token.
    public var client: Client {
        Client(serverURL: serverURL, transport: transport, middlewares: [Authorization(session: self)])
    }

    public var isSignedIn: Bool {
        (try? store.load()) != nil
    }

    /// Trades the provider's ID token for komado tokens and keeps them.
    public func signIn(idToken: String) async throws {
        try await exchange(.init(value1: .init(idToken: idToken)))
    }

    public func signOut() throws {
        try store.clear()
    }

    /// The access token to send, refreshed first when it is about to expire.
    func accessToken() async throws -> String {
        guard let tokens = try store.load() else { throw Failure.signedOut }
        if tokens.accessExpiresAt.timeIntervalSince(now()) > refreshMargin { return tokens.accessToken }
        do {
            try await exchange(.init(value2: .init(refreshToken: tokens.refreshToken)))
        } catch Failure.rejected(401, _) {
            // The refresh token expired or was used elsewhere: the user signs in again.
            try store.clear()
            throw Failure.signedOut
        }
        guard let refreshed = try store.load() else { throw Failure.signedOut }
        return refreshed.accessToken
    }

    private func exchange(_ body: Components.Schemas.TokenRequest) async throws {
        let output = try await anonymousClient.v1ExchangeToken(body: .json(body))
        switch output {
        case .ok(let ok):
            let tokens = try ok.body.json
            try store.save(
                StoredTokens(
                    accessToken: tokens.accessToken,
                    refreshToken: tokens.refreshToken,
                    accessExpiresAt: now().addingTimeInterval(TimeInterval(tokens.expiresIn))
                )
            )
        default:
            throw Failure.rejected(status: output.statusCode, code: output.problemCode)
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

extension Operations.V1ExchangeToken.Output {
    var statusCode: Int {
        switch self {
        case .ok: 200
        case .badRequest: 400
        case .unauthorized: 401
        case .forbidden: 403
        case .notFound: 404
        case .conflict: 409
        case .contentTooLarge: 413
        case .unprocessableContent: 422
        case .tooManyRequests: 429
        case .internalServerError: 500
        case .undocumented(let status, _): status
        }
    }

    var problemCode: String? {
        switch self {
        case .unauthorized(let r): try? r.body.applicationProblemJson.code
        case .unprocessableContent(let r): try? r.body.applicationProblemJson.code
        default: nil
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

// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoCore
import Testing

private let configuration = OIDCAuthorization.Configuration.google(
    clientID: "client-123",
    redirectURI: URL(string: "dev.komado.app:/oauth")!
)

@Test func derivesTheS256ChallengeFromTheVerifier() {
    let pkce = PKCE(verifier: "komado-test-verifier-0123456789-abcdefghijklmnop")
    #expect(pkce.challenge == "h5PqsAR9-9K1zwfSXLA0Feqot847mgdZ_tSwPy9M6dg")
    #expect(PKCE.generate().verifier != PKCE.generate().verifier)
}

@Test func asksOnlyForOpenIDWithPKCE() throws {
    let auth = OIDCAuthorization(configuration: configuration, pkce: PKCE(verifier: "v"), state: "s1")
    let items = URLComponents(url: auth.authorizationURL, resolvingAgainstBaseURL: false)!.queryItems!
    let query = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value!) })
    #expect(query["scope"] == "openid")
    #expect(query["code_challenge_method"] == "S256")
    #expect(query["code_challenge"] == PKCE(verifier: "v").challenge)
    #expect(query["state"] == "s1")
    #expect(query["client_id"] == "client-123")
}

@Test func acceptsOnlyTheCallbackForThisRequest() throws {
    let auth = OIDCAuthorization(configuration: configuration, state: "s1")
    #expect(try auth.code(fromCallback: URL(string: "dev.komado.app:/oauth?state=s1&code=c1")!) == "c1")
    #expect(throws: OIDCAuthorization.Failure.stateMismatch) {
        try auth.code(fromCallback: URL(string: "dev.komado.app:/oauth?state=other&code=c1")!)
    }
    #expect(throws: OIDCAuthorization.Failure.denied("access_denied")) {
        try auth.code(fromCallback: URL(string: "dev.komado.app:/oauth?state=s1&error=access_denied")!)
    }
}

@Test func tradesTheCodeWithTheVerifier() throws {
    let auth = OIDCAuthorization(configuration: configuration, pkce: PKCE(verifier: "the-verifier"), state: "s")
    let body = String(decoding: auth.tokenRequest(code: "c1").httpBody!, as: UTF8.self)
    #expect(body.contains("code_verifier=the-verifier"))
    #expect(body.contains("grant_type=authorization_code"))
    #expect(try OIDCAuthorization.idToken(fromTokenResponse: Data(#"{"id_token":"jwt"}"#.utf8)) == "jwt")
    #expect(throws: OIDCAuthorization.Failure.missingIDToken) {
        try OIDCAuthorization.idToken(fromTokenResponse: Data("{}".utf8))
    }
}

@Test func keepsTokensAndRefreshesThemBeforeTheyExpire() async throws {
    let clock = Locked(Date(timeIntervalSince1970: 1_800_000_000))
    let issued = Locked(0)
    let transport = MockTransport { operation, _ in
        switch operation {
        case "V1_exchangeToken":
            let n = issued.withLock { $0 += 1; return $0 }
            return (200, #"{"accessToken":"a\#(n)","refreshToken":"r\#(n)","expiresIn":3600}"#)
        default:
            return (200, #"{"userId":"usr_01J0000000000000000000000","away":false,"discoverable":true}"#)
        }
    }
    let store = MemoryTokenStore()
    let session = signedInSession(transport, store: store, now: { clock.value })

    try await session.signIn(idToken: "google-id-token")
    #expect(try store.load()?.accessToken == "a1")

    _ = try await session.client.meOpsGet()
    #expect(transport.sent.last?.request.headerFields[.authorization] == "Bearer a1")

    clock.value += 3600 - 30  // within the refresh margin
    _ = try await session.client.meOpsGet()
    #expect(transport.sent.last?.request.headerFields[.authorization] == "Bearer a2")
    #expect(try store.load()?.refreshToken == "r2")
}

@Test func signsOutWhenTheRefreshTokenIsRejected() async throws {
    let expired = Date(timeIntervalSince1970: 1_800_000_000)
    let transport = MockTransport { _, _ in (401, problem(401, "invalid_grant")) }
    let store = MemoryTokenStore(StoredTokens(accessToken: "old", refreshToken: "r", accessExpiresAt: expired))
    let session = signedInSession(transport, store: store, now: { expired })
    do {
        _ = try await session.client.meOpsGet()
        Issue.record("expected the call to require signing in again")
    } catch {
        #expect(KomadoSession.requiresSignIn(error))
    }
    #expect(try store.load() == nil)
}

@Test func endsTheSignInOnTheServerWhenSigningOut() async throws {
    let transport = MockTransport { _, _ in (204, "") }
    let store = MemoryTokenStore(StoredTokens(accessToken: "a", refreshToken: "r1", accessExpiresAt: .distantFuture))
    let session = signedInSession(transport, store: store)
    await session.revokeAndSignOut()
    #expect(try store.load() == nil)
    #expect(transport.sent.map(\.operationID) == ["V1_revokeToken"])
    let body = try #require(transport.sent.first?.body)
    #expect(try JSONSerialization.jsonObject(with: body) as? [String: String] == ["refreshToken": "r1"])
}

@Test func forgetsTheTokensEvenWhenTheServerCannotBeReached() async throws {
    let transport = MockTransport { _, _ in (500, problem(500, "internal")) }
    let store = MemoryTokenStore(StoredTokens(accessToken: "a", refreshToken: "r1", accessExpiresAt: .distantFuture))
    let session = signedInSession(transport, store: store)
    await session.revokeAndSignOut()
    #expect(try store.load() == nil)
    #expect(await !session.isSignedIn)
}

@Test func checksTheIDBeforeAskingAndReportsATakenID() async throws {
    #expect(ProfileSetup.isValidHandle("@tanaka_1"))
    #expect(!ProfileSetup.isValidHandle("tanaka"))
    #expect(!ProfileSetup.isValidHandle("@Tanaka"))
    #expect(!ProfileSetup.isValidDisplayName(""))

    let transport = MockTransport { _, _ in (409, problem(409, "handle_taken")) }
    let session = signedInSession(transport)
    await #expect(throws: ProfileSetup.Failure.handleTaken) {
        _ = try await ProfileSetup.setUp(client: session.client, handle: "@tanaka", displayName: "Tanaka")
    }
    await #expect(throws: ProfileSetup.Failure.invalidHandle) {
        _ = try await ProfileSetup.setUp(client: session.client, handle: "tanaka", displayName: "Tanaka")
    }
    #expect(transport.sent.count == 1)
}

@Test func recordsConsentToTheCurrentTerms() {
    let defaults = freshDefaults()
    let consent = TermsConsent(defaults: defaults)
    #expect(!consent.isAccepted)
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    consent.accept(at: date)
    #expect(consent.isAccepted)
    #expect(consent.acceptedAt == date)
    defaults.set("2025-01-01", forKey: "termsAcceptedVersion")
    #expect(!consent.isAccepted)
}


@Test func refreshesOnceForConcurrentRequests() async throws {
    let expired = Date(timeIntervalSince1970: 1_800_000_000)
    let refreshes = Locked(0)
    let transport = MockTransport { operation, _ in
        if operation == "V1_exchangeToken" {
            let n = refreshes.withLock { $0 += 1; return $0 }
            return (200, #"{"accessToken":"a\#(n)","refreshToken":"r\#(n)","expiresIn":3600}"#)
        }
        return (200, #"{"userId":"usr_01J0000000000000000000000","away":false,"discoverable":true}"#)
    }
    let store = MemoryTokenStore(StoredTokens(accessToken: "old", refreshToken: "r0", accessExpiresAt: expired))
    let session = signedInSession(transport, store: store, now: { expired })
    async let first = session.client.meOpsGet()
    async let second = session.client.meOpsGet()
    _ = try await (first, second)
    #expect(refreshes.value == 1)
}

@Test func formEncodesTheTokenRequest() {
    let auth = OIDCAuthorization(configuration: configuration, pkce: PKCE(verifier: "v"), state: "s")
    let body = String(decoding: auth.tokenRequest(code: "a+b&c=d e/f").httpBody!, as: UTF8.self)
    #expect(body.contains("code=a%2Bb%26c%3Dd%20e%2Ff&"))
    #expect(ProfileSetup.isValidDisplayName("Tanaka"))
    #expect(!ProfileSetup.isValidDisplayName("   "))
}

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

private final class Clock: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
}

@Test func keepsTokensAndRefreshesThemBeforeTheyExpire() async throws {
    let clock = Clock()
    let issued = Counter()
    let transport = MockTransport { operation, _ in
        switch operation {
        case "V1_exchangeToken":
            let n = issued.next()
            return (200, #"{"accessToken":"a\#(n)","refreshToken":"r\#(n)","expiresIn":3600}"#)
        default:
            return (200, #"{"userId":"usr_01J0000000000000000000000","away":false,"discoverable":true}"#)
        }
    }
    let store = MemoryTokenStore()
    let session = KomadoSession(serverURL: URL(string: "https://komado.example.com")!, transport: transport, store: store, now: { clock.now })

    try await session.signIn(idToken: "google-id-token")
    #expect(try store.load()?.accessToken == "a1")

    _ = try await session.client.meOpsGet()
    #expect(transport.sent.last?.request.headerFields[.authorization] == "Bearer a1")

    clock.now += 3600 - 30  // within the refresh margin
    _ = try await session.client.meOpsGet()
    #expect(transport.sent.last?.request.headerFields[.authorization] == "Bearer a2")
    #expect(try store.load()?.refreshToken == "r2")
}

@Test func signsOutWhenTheRefreshTokenIsRejected() async throws {
    let clock = Clock()
    let transport = MockTransport { _, _ in
        (401, #"{"type":"about:blank","title":"x","status":401,"code":"invalid_grant"}"#)
    }
    let store = MemoryTokenStore(StoredTokens(accessToken: "old", refreshToken: "r", accessExpiresAt: clock.now))
    let session = KomadoSession(serverURL: URL(string: "https://komado.example.com")!, transport: transport, store: store, now: { clock.now })
    do {
        _ = try await session.client.meOpsGet()
        Issue.record("expected the call to require signing in again")
    } catch {
        #expect(KomadoSession.requiresSignIn(error))
    }
    #expect(try store.load() == nil)
}

@Test func checksTheIDBeforeAskingAndReportsATakenID() async throws {
    #expect(ProfileSetup.isValidHandle("@tanaka_1"))
    #expect(!ProfileSetup.isValidHandle("tanaka"))
    #expect(!ProfileSetup.isValidHandle("@Tanaka"))
    #expect(!ProfileSetup.isValidDisplayName(""))

    let transport = MockTransport { _, _ in
        (409, #"{"type":"about:blank","title":"x","status":409,"code":"handle_taken"}"#)
    }
    let store = MemoryTokenStore(StoredTokens(accessToken: "a", refreshToken: "r", accessExpiresAt: .distantFuture))
    let session = KomadoSession(serverURL: URL(string: "https://komado.example.com")!, transport: transport, store: store)
    await #expect(throws: ProfileSetup.Failure.handleTaken) {
        _ = try await ProfileSetup.setUp(client: session.client, handle: "@tanaka", displayName: "Tanaka")
    }
    await #expect(throws: ProfileSetup.Failure.invalidHandle) {
        _ = try await ProfileSetup.setUp(client: session.client, handle: "tanaka", displayName: "Tanaka")
    }
    #expect(transport.sent.count == 1)
}

@Test func recordsConsentToTheCurrentTerms() {
    let name = "TermsConsentTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    let consent = TermsConsent(defaults: defaults)
    #expect(!consent.isAccepted)
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    consent.accept(at: date)
    #expect(consent.isAccepted)
    #expect(consent.acceptedAt == date)
    defaults.set("2025-01-01", forKey: "termsAcceptedVersion")
    #expect(!consent.isAccepted)
}

private final class Counter: @unchecked Sendable {
    private var value = 0
    private let lock = NSLock()
    func next() -> Int { lock.withLock { value += 1; return value } }
}

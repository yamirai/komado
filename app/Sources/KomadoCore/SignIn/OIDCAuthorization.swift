// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Signing in with the server's OIDC provider through the system browser with PKCE (spec 6.2).
/// komado.dev asks only for the openid scope, since it neither needs nor stores the email address
/// (D-007); a custom server also gets the email so it can restrict sign-in to its domains (D-080).
public struct OIDCAuthorization: Sendable {
    public struct Configuration: Sendable {
        public var authorizationEndpoint: URL
        public var tokenEndpoint: URL
        public var clientID: String
        public var redirectURI: URL
        public var scope: String

        public init(authorizationEndpoint: URL, tokenEndpoint: URL, clientID: String, redirectURI: URL, scope: String = "openid") {
            self.authorizationEndpoint = authorizationEndpoint
            self.tokenEndpoint = tokenEndpoint
            self.clientID = clientID
            self.redirectURI = redirectURI
            self.scope = scope
        }

        /// Google, with a native-app client (no client secret) and a custom-scheme redirect.
        public static func google(clientID: String, redirectURI: URL) -> Configuration {
            Configuration(
                authorizationEndpoint: URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!,
                tokenEndpoint: URL(string: "https://oauth2.googleapis.com/token")!,
                clientID: clientID,
                redirectURI: redirectURI
            )
        }
    }

    /// A native app's redirect URI on its own scheme (RFC 8252 7.1).
    public static func redirectURI(scheme: String) -> URL {
        URL(string: "\(scheme):/oauth2redirect")!
    }

    public enum Failure: Error, Equatable {
        case stateMismatch
        case denied(String)
        case missingCode
        case missingIDToken
    }

    public let configuration: Configuration
    public let pkce: PKCE
    public let state: String

    /// `state` defaults to 16 random bytes, which the callback must echo back.
    public init(configuration: Configuration, pkce: PKCE = .generate(), state: String? = nil) {
        self.configuration = configuration
        self.pkce = pkce
        self.state = state ?? Base64URL.encode(randomBytes(16))
    }

    /// The page to open in the browser.
    public var authorizationURL: URL {
        var components = URLComponents(url: configuration.authorizationEndpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: configuration.clientID),
            URLQueryItem(name: "redirect_uri", value: configuration.redirectURI.absoluteString),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: configuration.scope),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
        ]
        return components.url!
    }

    /// The authorization code from the redirect, after checking that it answers this request.
    public func code(fromCallback url: URL) throws -> String {
        guard url.queryValue("state") == state else { throw Failure.stateMismatch }
        if let error = url.queryValue("error") { throw Failure.denied(error) }
        guard let code = url.queryValue("code"), !code.isEmpty else { throw Failure.missingCode }
        return code
    }

    /// The request that trades the code for tokens at the provider.
    public func tokenRequest(code: String) -> URLRequest {
        var request = URLRequest(url: configuration.tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let form = [
            ("grant_type", "authorization_code"),
            ("code", code),
            ("client_id", configuration.clientID),
            ("redirect_uri", configuration.redirectURI.absoluteString),
            ("code_verifier", pkce.verifier),
        ]
        request.httpBody = Data(form.map { "\($0)=\(Self.formEncode($1))" }.joined(separator: "&").utf8)
        return request
    }

    /// application/x-www-form-urlencoded: everything but unreserved characters is escaped, so `+`,
    /// `&` and `=` in a value reach the provider unchanged.
    static func formEncode(_ value: String) -> String {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: unreserved)!
    }

    /// The ID token in the provider's token response; the server verifies it (D-058).
    public static func idToken(fromTokenResponse data: Data) throws -> String {
        struct Response: Decodable { let id_token: String? }
        guard let token = try JSONDecoder().decode(Response.self, from: data).id_token else {
            throw Failure.missingIDToken
        }
        return token
    }
}

// SPDX-License-Identifier: Apache-2.0
import Foundation

/// What a custom server says about itself at /.well-known/komado, and the sign-in its OIDC
/// provider offers (spec 6.4, D-082).
public struct ServerDiscovery: Equatable, Sendable {
    public static let callbackScheme = "dev.komado.app"
    /// The redirect URI the organization registers for komado with its provider.
    public static let redirectURI = OIDCAuthorization.redirectURI(scheme: callbackScheme)
    /// The API version this app speaks.
    static let apiVersion = "v1"

    public enum Failure: Error, Equatable {
        case notHTTPS
        case unreachable
        /// The address answers, but not as a komado server.
        case notKomado
        /// A komado server that no longer serves this app's API version.
        case unsupportedVersion
        /// The server's sign-in provider could not be read.
        case noProvider
    }

    public let server: URL
    public let issuer: URL
    public let clientID: String

    /// Reads the server's document, checking it serves this app's API version.
    public static func fetch(server: URL, load: @Sendable (URL) async throws -> Data = Self.load) async throws -> ServerDiscovery {
        guard server.scheme == "https", server.host != nil else { throw Failure.notHTTPS }
        let data: Data
        do { data = try await load(server.appending(path: ".well-known/komado")) } catch { throw Failure.unreachable }
        struct WellKnown: Decodable {
            struct OIDC: Decodable { let issuer: URL; let clientId: String }
            let apiVersions: [String]
            let oidc: OIDC
        }
        guard let document = try? JSONDecoder().decode(WellKnown.self, from: data) else { throw Failure.notKomado }
        guard document.apiVersions.contains(apiVersion) else { throw Failure.unsupportedVersion }
        guard document.oidc.issuer.scheme == "https" else { throw Failure.noProvider }
        return ServerDiscovery(server: server, issuer: document.oidc.issuer, clientID: document.oidc.clientId)
    }

    /// The provider's endpoints from its OpenID discovery document.
    public func signInConfiguration(load: @Sendable (URL) async throws -> Data = Self.load) async throws -> OIDCAuthorization.Configuration {
        struct Provider: Decodable {
            let issuer: String
            let authorization_endpoint: URL
            let token_endpoint: URL
        }
        // The document must name the issuer it was fetched for (OpenID Connect Discovery 4.3), so a
        // server cannot send the sign-in somewhere else.
        func trimmed(_ value: String) -> String { value.hasSuffix("/") ? String(value.dropLast()) : value }
        guard let data = try? await load(issuer.appending(path: ".well-known/openid-configuration")),
            let provider = try? JSONDecoder().decode(Provider.self, from: data),
            trimmed(provider.issuer) == trimmed(issuer.absoluteString),
            provider.authorization_endpoint.scheme == "https", provider.token_endpoint.scheme == "https"
        else { throw Failure.noProvider }
        return OIDCAuthorization.Configuration(
            authorizationEndpoint: provider.authorization_endpoint,
            tokenEndpoint: provider.token_endpoint,
            clientID: clientID,
            redirectURI: Self.redirectURI,
            // The server checks the verified address against its sign-in domains and never stores it.
            scope: "openid email"
        )
    }

    /// A successful response's body.
    @Sendable public static func load(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.unreachable }
        return data
    }

    public static func describe(_ failure: Failure) -> String {
        switch failure {
        case .notHTTPS: String(localized: "Enter an https:// address.")
        case .unreachable: String(localized: "The server could not be reached.")
        case .notKomado: String(localized: "This address is not a komado server.")
        case .unsupportedVersion: String(localized: "This server does not support this version of komado.")
        case .noProvider: String(localized: "The server's sign-in provider could not be read.")
        }
    }
}

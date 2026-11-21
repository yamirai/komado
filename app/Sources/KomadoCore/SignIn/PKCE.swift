// SPDX-License-Identifier: Apache-2.0
import CryptoKit
import Foundation

/// A PKCE pair (RFC 7636): the verifier stays in the app, the S256 challenge goes to the provider.
public struct PKCE: Sendable {
    public let verifier: String
    public let challenge: String

    public init(verifier: String) {
        self.verifier = verifier
        self.challenge = Base64URL.encode(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    /// A new pair with a verifier of 32 random bytes.
    public static func generate() -> PKCE {
        PKCE(verifier: Base64URL.encode(randomBytes(32)))
    }
}

func randomBytes(_ count: Int) -> Data {
    var bytes = [UInt8](repeating: 0, count: count)
    precondition(SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess)
    return Data(bytes)
}

enum Base64URL {
    static func encode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

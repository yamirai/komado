// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The link inside an invite's QR code: `komado://invite?token=…&server=…` (D-061).
public struct InviteLink: Equatable, Sendable {
    public let token: String
    public let server: URL

    public init?(_ url: URL) {
        guard
            url.scheme == "komado",
            url.host() == "invite",
            let token = url.queryValue("token"), !token.isEmpty,
            let server = url.queryValue("server").flatMap(URL.init(string:)),
            // An invite never moves the app to a server over plain HTTP (spec 7.8).
            server.scheme == "https", server.host != nil
        else { return nil }
        self.token = token
        self.server = server
    }

    /// Whether the invite was made on this server; the app does not follow an invite elsewhere.
    public func isFor(server other: URL) -> Bool {
        server.sameOrigin(as: other)
    }

    public init?(_ text: String) {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        self.init(url)
    }
}

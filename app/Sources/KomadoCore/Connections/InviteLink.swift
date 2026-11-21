// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The link inside an invite's QR code: `komado://invite?token=…&server=…` (D-061).
public struct InviteLink: Equatable, Sendable {
    public let token: String
    public let server: URL

    public init?(_ url: URL) {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = components?.queryItems ?? []
        let value = { (name: String) in items.first { $0.name == name }?.value }
        guard
            url.scheme == "komado",
            components?.host == "invite",
            let token = value("token"), !token.isEmpty,
            let server = value("server").flatMap(URL.init(string:)),
            // An invite never moves the app to a server over plain HTTP (spec 7.8).
            server.scheme == "https", server.host != nil
        else { return nil }
        self.token = token
        self.server = server
    }

    public init?(_ text: String) {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        self.init(url)
    }
}

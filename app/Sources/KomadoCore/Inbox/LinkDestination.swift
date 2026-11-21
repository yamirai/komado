// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// Where an attached link leads (spec 7.5). Only web pages open, and only after the user has seen
/// the destination; the app never fetches it on its own.
public struct LinkDestination: Equatable, Sendable {
    public let url: URL
    /// The host as shown for confirmation, so a misleading title cannot hide where the link goes.
    public let host: String

    public init?(_ link: Components.Schemas.AttachedLink) {
        guard let url = URL(string: link.url) else { return nil }
        self.init(url: url)
    }

    public init?(url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
            let host = url.host(), !host.isEmpty
        else { return nil }
        self.url = url
        self.host = host
    }
}

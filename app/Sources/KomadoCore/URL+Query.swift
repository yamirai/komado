// SPDX-License-Identifier: Apache-2.0
import Foundation

extension URL {
    /// The first value of a query parameter.
    func queryValue(_ name: String) -> String? {
        URLComponents(url: self, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }

    /// Scheme, host and port: what makes two URLs the same server.
    func sameOrigin(as other: URL) -> Bool {
        scheme == other.scheme && host == other.host && port == other.port
    }
}

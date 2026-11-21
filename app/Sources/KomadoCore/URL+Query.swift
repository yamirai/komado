// SPDX-License-Identifier: Apache-2.0
import Foundation

extension URL {
    /// The first value of a query parameter.
    func queryValue(_ name: String) -> String? {
        URLComponents(url: self, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }

    /// Scheme, host and port: what makes two URLs the same server. Hosts ignore case and an omitted
    /// port is the scheme's default.
    func sameOrigin(as other: URL) -> Bool {
        func origin(_ url: URL) -> (String?, String?, Int?) {
            let scheme = url.scheme?.lowercased()
            let defaultPort = scheme == "https" ? 443 : scheme == "http" ? 80 : nil
            return (scheme, url.host()?.lowercased(), url.port ?? defaultPort)
        }
        return origin(self) == origin(other)
    }
}

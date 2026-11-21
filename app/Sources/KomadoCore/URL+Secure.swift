// SPDX-License-Identifier: Apache-2.0
import Foundation

extension URL {
    /// HTTPS, or HTTP to this Mac itself for a server run locally during development.
    var isSecureTransport: Bool {
        switch scheme?.lowercased() {
        case "https": true
        case "http": ["localhost", "127.0.0.1", "::1"].contains(host()?.lowercased() ?? "")
        default: false
        }
    }
}

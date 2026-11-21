// SPDX-License-Identifier: Apache-2.0
import CryptoKit
import Foundation

extension Data {
    /// The lowercase hex SHA-256 the contract uses for asset content (D-034).
    var sha256Hex: String {
        SHA256.hash(data: self).map { String(format: "%02x", $0) }.joined()
    }
}

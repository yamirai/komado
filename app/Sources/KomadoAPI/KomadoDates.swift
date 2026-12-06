// SPDX-License-Identifier: Apache-2.0
import Foundation
import OpenAPIRuntime

extension Configuration {
    /// How every komado client reads and writes the API's date-time fields.
    public static let komado = Configuration(dateTranscoder: KomadoDateTranscoder())
}

/// RFC 3339 dates with or without fractional seconds. The server writes milliseconds
/// (JavaScript's `toISOString()`), which the runtime's default `.iso8601` rejects.
struct KomadoDateTranscoder: DateTranscoder {
    private let fractional = ISO8601DateTranscoder.iso8601WithFractionalSeconds
    private let whole = ISO8601DateTranscoder.iso8601

    func encode(_ date: Date) throws -> String {
        try fractional.encode(date)
    }

    func decode(_ string: String) throws -> Date {
        if let date = try? fractional.decode(string) { return date }
        return try whole.decode(string)
    }
}

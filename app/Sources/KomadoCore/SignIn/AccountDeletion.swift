// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// Deleting the user's account from the app (spec 6.3). It removes their connections and the posts
/// they sent, and their ID can never be used again, so the user types the ID to confirm.
public enum AccountDeletion {
    public enum Failure: Error, Equatable {
        case failed
    }

    /// Whether what the user typed is their own ID, ignoring surrounding spaces and a missing `@`.
    public static func confirms(_ typed: String, handle: String) -> Bool {
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed == handle || "@\(typed)" == handle
    }

    public static func delete(client: Client) async throws {
        switch try await client.meOpsDelete() {
        case .noContent: return
        case .unauthorized: throw KomadoSession.Failure.signedOut
        default: throw Failure.failed
        }
    }
}

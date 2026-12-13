// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// The first-time ID and display name (spec 6.3): the ID is set once and never changes (D-013).
public enum ProfileSetup {
    public enum Failure: Error, Equatable {
        case invalidHandle
        case invalidDisplayName
        case handleTaken
        case rejected
    }

    /// `@` and 3 to 30 lowercase letters, digits or `_` (D-063); checked before asking the server.
    public static func isValidHandle(_ handle: String) -> Bool {
        handle.wholeMatch(of: /@[a-z0-9_]{3,30}/) != nil
    }

    public static func isValidDisplayName(_ name: String) -> Bool {
        (1...50).contains(name.count) && !name.allSatisfy(\.isWhitespace)
    }

    public static func setUp(
        client: Client,
        handle: String,
        displayName: String
    ) async throws -> Components.Schemas.Me {
        let displayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidHandle(handle) else { throw Failure.invalidHandle }
        guard isValidDisplayName(displayName) else { throw Failure.invalidDisplayName }
        let output = try await client.meOpsUpdate(body: .json(.init(handle: handle, displayName: displayName)))
        switch output {
        case .ok(let ok):
            return try ok.body.json
        case .conflict(let conflict) where (try? conflict.body.applicationProblemJson.code.known) == .handleTaken:
            throw Failure.handleTaken
        case .unauthorized:
            throw KomadoSession.Failure.signedOut
        default:
            throw Failure.rejected
        }
    }
}

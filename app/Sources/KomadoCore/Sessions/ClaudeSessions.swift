// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A Claude Code session as `claude agents --json` lists it (spec 7.6).
public struct ClaudeSession: Equatable, Sendable, Identifiable {
    public enum Activity: Equatable, Sendable {
        case working, waitingForInput, waitingForConfirmation
        case other(String)
    }

    /// The conversation's ID, which questions sent from the session carry.
    public let sessionID: String
    /// The background session's ID that `claude attach` takes; interactive sessions have none.
    public let attachID: String?
    public let name: String?
    public let directory: String?
    public let isBackground: Bool
    public let activity: Activity

    public var id: String { sessionID }
    /// Only background sessions can be opened in the app.
    public var canOpen: Bool { isBackground && attachID != nil }

    /// The sessions in the output, or nil when it is not the expected list. The fields were read
    /// from Claude Code 2.1: kind, sessionId, id, name, cwd, and state or status.
    public static func parse(_ data: Data) -> [ClaudeSession]? {
        guard let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        return entries.compactMap { entry in
            guard let sessionID = entry["sessionId"] as? String else { return nil }
            let isBackground = entry["kind"] as? String == "background"
            return ClaudeSession(
                sessionID: sessionID,
                attachID: isBackground ? entry["id"] as? String : nil,
                name: entry["name"] as? String,
                directory: entry["cwd"] as? String,
                isBackground: isBackground,
                activity: activity((entry["state"] ?? entry["status"]) as? String ?? "")
            )
        }
    }

    /// The background session a question was asked from, if it can be opened (spec 7.6).
    public static func openable(for sessionID: String?, in sessions: [ClaudeSession]) -> ClaudeSession? {
        guard let sessionID else { return nil }
        return sessions.first { $0.sessionID == sessionID && $0.canOpen }
    }

    static func activity(_ value: String) -> Activity {
        switch value {
        case "busy": .working
        case "idle": .waitingForInput
        case "blocked": .waitingForConfirmation
        default: .other(value)
        }
    }
}

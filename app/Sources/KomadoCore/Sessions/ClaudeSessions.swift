// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A Claude Code session as `claude agents --json` lists it (spec 7.6).
public struct ClaudeSession: Equatable, Sendable, Identifiable {
    public enum Activity: Equatable, Sendable {
        case working, waitingForInput, waitingForConfirmation
        case other(String)
    }

    /// The conversation's ID, which questions sent from the session carry; a session that has not
    /// started one yet may have none.
    public let sessionID: String?
    /// The background session's ID that `claude attach` takes; interactive sessions have none.
    public let attachID: String?
    public let name: String?
    public let directory: String?
    public let isBackground: Bool
    public let activity: Activity

    public var id: String { sessionID ?? attachID ?? "\(name ?? "")@\(directory ?? "")" }
    /// Only background sessions can be opened in the app.
    public var canOpen: Bool { isBackground && attachID != nil }

    /// Claude Code's sessions, or nil when `claude agents --json` failed or printed something else;
    /// call it off the main thread.
    public static func list(claude: URL) -> [ClaudeSession]? {
        guard let result = try? ClaudeIntegration.run(claude, ["agents", "--json"], timeout: 15), result.status == 0 else {
            return nil
        }
        return parse(Data(result.output.utf8))
    }

    /// The sessions in the output, or nil when it is not the expected list. Claude Code names the
    /// fields kind, sessionId, id, name, cwd, and state or status.
    public static func parse(_ data: Data) -> [ClaudeSession]? {
        guard let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        return entries.map { entry in
            let isBackground = entry["kind"] as? String == "background"
            return ClaudeSession(
                sessionID: entry["sessionId"] as? String,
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
